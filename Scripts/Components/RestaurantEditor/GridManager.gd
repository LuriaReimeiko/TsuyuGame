extends Node

## Responsibilities:
##   - Track cell state for every cell up to ROOM_MAX.
##   - Validate placement and removal requests.
##   - Run BFS reachability from the entrance after every mutation.
##   - Emit signals for the editor to react to.
##   - Serialize / deserialize to a flat Dictionary for SaveManager.

# ------------------------------------------------------------------ #
#  Cell data                                                         #
# ------------------------------------------------------------------ #

class CellData:
	var state: int = GridConstants.CellState.OUT_OF_BOUNDS  ## CellState value.
	var walkable: bool = false               ## Can NPCs and the player pass through?
	var occupant_id: StringName = &""        ## ID of the placed PlaceableData, or empty.
	var reachable: bool = false              ## Set by BFS after each mutation.
	var rotation_steps: int = 0              ## 90CW degrees rotation of the Placeable

	func reset_to_empty() -> void:
		state = GridConstants.CellState.EMPTY
		walkable = true
		occupant_id = &""
		reachable = false

# ------------------------------------------------------------------ #
#  Signals                                                           #
# ------------------------------------------------------------------ #

## Emitted after any placement or removal. Editor redraws affected cells.
signal grid_changed(affected_cells: Array)  ## Array[Vector2i]

## Emitted after every BFS pass. Contains all interest-point cells
## (chairs, counters) that are not reachable from the entrance.
signal unreachable_flagged(unreachable_cells: Array)  ## Array[Vector2i]

## Emitted when the active room size changes (upgrade purchased).
signal room_resized(new_size: Vector2i)

# ------------------------------------------------------------------ #
#  State                                                             #
# ------------------------------------------------------------------ #

## Full grid, sized to ROOM_MAX. Indexed as _grid[x][y].
var _grid: Array = []  ## Array[Array[CellData]]

## Currently active room dimensions (in cells). Starts at ROOM_START.
var _room_size: Vector2i = Vector2i(
	GridConstants.ROOM_START_W,
	GridConstants.ROOM_START_H
)

## The entrance cell : BFS starts here. Fixed at bottom-center of the room.
## Recalculated on room resize.
var _entrance_cell: Vector2i = Vector2i.ZERO

## All interest-point cells (chairs, counters) registered after placement.
## Used by BFS to identify which cells to flag.
var _interest_cells: Array = []  ## Array[Vector2i]

# ------------------------------------------------------------------ #
#  Lifecycle                                                         #
# ------------------------------------------------------------------ #

func _ready() -> void:
	_init_grid()
	_apply_room_size(_room_size)

# ------------------------------------------------------------------ #
#  Public API : room                                                 #
# ------------------------------------------------------------------ #

func get_room_size() -> Vector2i:
	return _room_size

## Expand the room to [param new_size]. Clamped to ROOM_MAX.
## Newly exposed cells become EMPTY + walkable.
## Emits room_resized and runs BFS.
func set_room_size(new_size: Vector2i) -> void:
	var clamped := Vector2i(
		clampi(new_size.x, GridConstants.ROOM_START_W, GridConstants.ROOM_MAX_W),
		clampi(new_size.y, GridConstants.ROOM_START_H, GridConstants.ROOM_MAX_H)
	)
	if clamped == _room_size:
		return
	
	_apply_room_size(clamped)
	_recalculate_entrance()
	_run_bfs()
	room_resized.emit(_room_size)

# ------------------------------------------------------------------ #
#  Public API : placement                                            #
# ------------------------------------------------------------------ #

## Returns true if all cells in [param footprint] are EMPTY and in-bounds.
func can_place(footprint: Array) -> bool:  ## footprint: Array[Vector2i]
	for cell in footprint:
		if not _is_in_room(cell): return false
		if cell == _entrance_cell: return false
		if _grid[cell.x][cell.y].state != GridConstants.CellState.EMPTY: return false
	return true

## Place an object with [param placeable_id] at [param footprint].
## [param walkable] determines whether NPCs can pass through these cells.
## [param is_interest_point] marks cells that BFS should flag if unreachable.
## Returns true on success.
func place(footprint: Array, placeable_id: StringName, walkable: bool,
		   is_interest_point: bool, rotation_steps: int = 0) -> bool:
	if not can_place(footprint):
		return false
	
	for cell in footprint:
		var data: CellData = _grid[cell.x][cell.y]
		data.state = GridConstants.CellState.OCCUPIED
		data.walkable = walkable
		var instance_id := StringName("%s@%d,%d" % [placeable_id, footprint[0].x, footprint[0].y])
		data.occupant_id = instance_id
		data.rotation_steps = rotation_steps
		if is_interest_point:
			_interest_cells.append(cell)
	
	_run_bfs()
	grid_changed.emit(footprint)
	EventBus.grid_changed.emit()
	return true

## Remove the object occupying [param footprint]. All cells become EMPTY.
func remove(footprint: Array) -> void:  ## Array[Vector2i]
	var changed: Array = []
	for cell in footprint:
		if not _is_in_room(cell):
			continue
		var data: CellData = _grid[cell.x][cell.y]
		_interest_cells.erase(cell)
		data.reset_to_empty()
		changed.append(cell)
	
	if changed.is_empty():
		return
	
	_run_bfs()
	grid_changed.emit(changed)
	EventBus.grid_changed.emit()

func register_interest_cell(cell: Vector2i) -> void:
	if not _interest_cells.has(cell):
		_interest_cells.append(cell)

# ------------------------------------------------------------------ #
#  Public API : queries                                              #
# ------------------------------------------------------------------ #

func get_cell(cell: Vector2i) -> CellData:
	if not _is_in_max_bounds(cell):
		return null
	return _grid[cell.x][cell.y]

func is_empty(cell: Vector2i) -> bool:
	if not _is_in_room(cell):
		return false
	return _grid[cell.x][cell.y].state == GridConstants.CellState.EMPTY

func is_walkable(cell: Vector2i) -> bool:
	if not _is_in_room(cell):
		return false
	return _grid[cell.x][cell.y].walkable

func is_in_room(cell: Vector2i) -> bool:
	return _is_in_room(cell)

func get_entrance_cell() -> Vector2i:
	return _entrance_cell

## Returns all EMPTY cells within the current room bounds.
func get_all_empty_cells() -> Array:  ## Array[Vector2i]
	var result: Array = []
	for x in range(_room_size.x):
		for y in range(_room_size.y):
			if _grid[x][y].state == GridConstants.CellState.EMPTY:
				result.append(Vector2i(x, y))
	return result

# ------------------------------------------------------------------ #
#  Serialization                                                     #
# ------------------------------------------------------------------ #

## Returns a Dictionary suitable for SaveManager.set_section("grid", ...)
func serialize() -> Dictionary:
	var cells: Array = []
	for x in range(GridConstants.ROOM_MAX_W):
		for y in range(GridConstants.ROOM_MAX_H):
			var data: CellData = _grid[x][y]
			if data.state == GridConstants.CellState.OCCUPIED:
				cells.append({
					"x":              x,
					"y":              y,
					"occupant_id":    str(data.occupant_id),
					"walkable":       data.walkable,
					"rotation_steps": data.rotation_steps,
				})
	
	return {
		"room_w":   _room_size.x,
		"room_h":   _room_size.y,
		"occupied": cells,
	}

## Restore grid state from a Dictionary produced by serialize().
## The caller (RestaurantEditor) must re-register interest points
## from PlaceableData after this call if needed.
func deserialize(data: Dictionary) -> void:
	_init_grid()
	
	var w: int = data.get("room_w", GridConstants.ROOM_START_W)
	var h: int = data.get("room_h", GridConstants.ROOM_START_H)
	_apply_room_size(Vector2i(w, h))
	_recalculate_entrance()
	
	for entry in data.get("occupied", []):
		var cell := Vector2i(entry["x"], entry["y"])
		if not _is_in_max_bounds(cell):
			continue
		var cd: CellData = _grid[cell.x][cell.y]
		cd.state = GridConstants.CellState.OCCUPIED
		cd.walkable = entry.get("walkable", false)
		cd.occupant_id = StringName(entry.get("occupant_id", ""))
		cd.rotation_steps = entry.get("rotation_steps", 0)

# ------------------------------------------------------------------ #
#  BFS reachability                                                  #
# ------------------------------------------------------------------ #

func force_bfs() -> void:
	_run_bfs()

## Flood-fill walkable cells from the entrance.
## Any interest point cell not reached is flagged as unreachable.
func _run_bfs() -> void:
	# Reset reachable flags on all in-room cells.
	for x in range(_room_size.x):
		for y in range(_room_size.y):
			_grid[x][y].reachable = false
	
	# BFS from entrance.
	var queue: Array = [_entrance_cell]
	var visited: Dictionary = {}
	visited[_entrance_cell] = true
	
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		
		if not _is_in_room(current): continue
		
		var cd: CellData = _grid[current.x][current.y]
		if cd.state == GridConstants.CellState.OUT_OF_BOUNDS: continue
		if not cd.walkable: continue
		
		cd.reachable = true
		
		for neighbor in _get_neighbors(current):
			if visited.has(neighbor): continue
			visited[neighbor] = true
			queue.append(neighbor)
	
	# Collect unreachable interest cells.
	var flagged: Array = []
	for cell in _interest_cells:
		# Interest points are not walkable themselves : check adjacent cells.
		if not _has_reachable_neighbor(cell):
			flagged.append(cell)
	
	unreachable_flagged.emit(flagged)
	EventBus.unreachable_flagged.emit(flagged)

# ------------------------------------------------------------------ #
#  Internal : grid setup                                             #
# ------------------------------------------------------------------ #

func _init_grid() -> void:
	_grid.clear()
	_interest_cells.clear()
	for x in range(GridConstants.ROOM_MAX_W):
		var column: Array = []
		for y in range(GridConstants.ROOM_MAX_H):
			column.append(CellData.new())
		_grid.append(column)


func _apply_room_size(new_size: Vector2i) -> void:
	_room_size = new_size
	# Mark cells inside the room as EMPTY, outside as OUT_OF_BOUNDS.
	for x in range(GridConstants.ROOM_MAX_W):
		for y in range(GridConstants.ROOM_MAX_H):
			var cd: CellData = _grid[x][y]
			if x < _room_size.x and y < _room_size.y:
				if cd.state == GridConstants.CellState.OUT_OF_BOUNDS:
					cd.reset_to_empty()
			else:
				cd.state = GridConstants.CellState.OUT_OF_BOUNDS
				cd.walkable = false
	_recalculate_entrance()

func _recalculate_entrance() -> void:
	## Entrance is fixed at the bottom-center of the active room.
	_entrance_cell = Vector2i(_room_size.x / 2.0, _room_size.y - 1)

# ------------------------------------------------------------------ #
#  Internal : helpers                                                #
# ------------------------------------------------------------------ #

func _is_in_room(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < _room_size.x and cell.y >= 0 and cell.y < _room_size.y

func _is_in_max_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < GridConstants.ROOM_MAX_W and cell.y >= 0 and cell.y < GridConstants.ROOM_MAX_H

func _get_neighbors(cell: Vector2i) -> Array:  ## Array[Vector2i]
	return [
		cell + Vector2i( 1,  0),
		cell + Vector2i(-1,  0),
		cell + Vector2i( 0,  1),
		cell + Vector2i( 0, -1),
	]

func _has_reachable_neighbor(cell: Vector2i) -> bool:
	for neighbor in _get_neighbors(cell):
		if not _is_in_room(neighbor): continue
		if _grid[neighbor.x][neighbor.y].reachable: return true
	return false
