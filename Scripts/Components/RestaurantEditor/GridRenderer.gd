extends Node2D

# ------------------------------------------------------------------ #
#  Visual config                                                     #
# ------------------------------------------------------------------ #

## Grid cell border.
const COLOR_GRID_LINE:      Color = Color(0.3, 0.3, 0.3, 0.5)

## Empty walkable cell fill.
const COLOR_EMPTY:          Color = Color(0.15, 0.15, 0.15, 0.6)

## Occupied cell fill (placeholder : replaced by sprite when art exists).
const COLOR_OCCUPIED:       Color = Color(0.4, 0.55, 0.4, 0.8)

## Cell highlighted under the placement ghost (valid position).
const COLOR_GHOST_VALID:    Color = Color(0.3, 0.8, 0.3, 0.4)

## Cell highlighted under the placement ghost (invalid position).
const COLOR_GHOST_INVALID:  Color = Color(0.8, 0.2, 0.2, 0.4)

## Unreachable interest-point highlight.
const COLOR_UNREACHABLE:    Color = Color(0.9, 0.4, 0.1, 0.7)

## Entrance cell marker.
const COLOR_ENTRANCE:       Color = Color(0.2, 0.6, 0.9, 0.5)

## Out-of-bounds cell fill (visible room boundary).
const COLOR_OUT_OF_BOUNDS:  Color = Color(0.05, 0.05, 0.05, 0.8)

const CS: int = GridConstants.CELL_SIZE  ## Shorthand used throughout draw calls.

# ------------------------------------------------------------------ #
#  References                                                        #
# ------------------------------------------------------------------ #

## Set by RestaurantEditor after _ready().
var grid_manager: Node = null  ## GridManager
var placeable_registry: Node = null ## Registry

## Cells to draw a ghost preview on. Set by PlacementController each frame.
var ghost_cells: Array = [] ## Array[Vector2i]
var ghost_id: StringName = &""
var ghost_rotation_steps: int = 0
var ghost_valid: bool = true

## Cells currently flagged as unreachable.
var _unreachable_cells: Array = []  ## Array[Vector2i]

# ------------------------------------------------------------------ #
#  Lifecycle                                                         #
# ------------------------------------------------------------------ #

func _ready() -> void:
	## GridManager reference is injected by RestaurantEditor after both
	## nodes are ready. Use call_deferred from RestaurantEditor or set
	## it in RestaurantEditor._ready() after @onready resolution.
	pass

# ------------------------------------------------------------------ #
#  Public API                                                        #
# ------------------------------------------------------------------ #

## Redraw the entire grid. Called on load and after room resize.
func full_redraw() -> void:
	queue_redraw()

## Redraw only specific cells. Called after a placement or removal.
## At this scale (max 16×12 = 192 cells) a full redraw is cheap enough,
## so we just queue_redraw the whole canvas. If performance becomes an
## issue, switch to per-cell SubViewports.
func redraw_cells(_cells: Array) -> void:
	queue_redraw()

## Update which cells are flagged as unreachable and redraw.
func set_unreachable_highlights(cells: Array) -> void:
	_unreachable_cells = cells
	queue_redraw()

## Update the ghost preview cells (called every frame by PlacementController).
func set_ghost(cells: Array, valid: bool, id: StringName = &"", rotation_steps: int = 0) -> void:
	ghost_cells = cells
	ghost_valid = valid
	ghost_id = id
	ghost_rotation_steps = rotation_steps
	queue_redraw()

## Clear the ghost preview (no active placeable or mouse off-grid).
func clear_ghost() -> void:
	ghost_cells = []
	ghost_id = &""
	ghost_rotation_steps = 0
	queue_redraw()

# ------------------------------------------------------------------ #
#  Drawing                                                           #
# ------------------------------------------------------------------ #

func _draw() -> void:
	if grid_manager == null: return
	var entrance = grid_manager.get_entrance_cell()
	
	# Pass 1: fills and grid lines
	for x in range(GridConstants.ROOM_MAX_W):
		for y in range(GridConstants.ROOM_MAX_H):
			var cell := Vector2i(x, y)
			var rect := Rect2(x * CS, y * CS, CS, CS)
			var cd = grid_manager.get_cell(cell)
			if cd == null: continue
			match cd.state:
				GridConstants.CellState.OUT_OF_BOUNDS:
					continue
				GridConstants.CellState.EMPTY:
					draw_rect(rect, COLOR_EMPTY)
				GridConstants.CellState.OCCUPIED:
					draw_rect(rect, COLOR_OCCUPIED)
			draw_rect(rect, COLOR_GRID_LINE, false, 1.0)
	
	# Pass 2: sprites
	for x in range(GridConstants.ROOM_MAX_W):
		for y in range(GridConstants.ROOM_MAX_H):
			var cell := Vector2i(x, y)
			var cd = grid_manager.get_cell(cell)
			if cd == null or cd.state != GridConstants.CellState.OCCUPIED: continue
			_draw_tile(cd.occupant_id, cell, Rect2(x * CS, y * CS, CS, CS), cd.rotation_steps)
	
	# Pass 3: overlays (entrance, unreachable, ghost)
	draw_rect(Rect2(entrance.x * CS, entrance.y * CS, CS, CS), COLOR_ENTRANCE)
	for cell in _unreachable_cells:
		draw_rect(Rect2(cell.x * CS, cell.y * CS, CS, CS), COLOR_UNREACHABLE)
	if not ghost_cells.is_empty():
		var ghost_color := COLOR_GHOST_VALID if ghost_valid else COLOR_GHOST_INVALID
		for cell in ghost_cells:
			var rect := Rect2(cell.x * CS, cell.y * CS, CS, CS)
			draw_rect(rect, ghost_color)
			_draw_ghost_tile(ghost_valid)

func _draw_tile(id: StringName, cell: Vector2i, _rect: Rect2, rotation_steps: int) -> void:
	var type_id := StringName(id.split("@")[0])
	var pdata: PlaceableData = placeable_registry.get_placeable(type_id)
	if not pdata or not pdata.placed_sprite: return
	if not _is_footprint_origin(cell, type_id): return
	
	# Collect all cells belonging to this instance.
	var instance_cells := _get_instance_cells(id)
	
	# Bounding box of the placed footprint in world pixels.
	var min_cell = instance_cells[0]
	var max_cell = instance_cells[0]
	for c in instance_cells:
		min_cell = Vector2i(mini(min_cell.x, c.x), mini(min_cell.y, c.y))
		max_cell = Vector2i(maxi(max_cell.x, c.x), maxi(max_cell.y, c.y))
	
	var bbox_origin := Vector2(min_cell.x * CS, min_cell.y * CS)
	var bbox_size   := Vector2((max_cell.x - min_cell.x + 1) * CS, (max_cell.y - min_cell.y + 1) * CS)
	
	var texture    := pdata.placed_sprite
	var pivot      := bbox_origin + bbox_size / 2.0
	var angle      = rotation_steps * PI / 2.0
	
	draw_set_transform(pivot, angle)
	draw_texture(texture, -texture.get_size() / 2.0)
	draw_set_transform(Vector2.ZERO, 0.0)

func _draw_ghost_tile(valid: bool) -> void:
	if ghost_id.is_empty(): return
	var min_cell := ghost_cells[0] as Vector2i
	var max_cell := ghost_cells[0] as Vector2i
	for c in ghost_cells:
		min_cell = Vector2i(mini(min_cell.x, c.x), mini(min_cell.y, c.y))
		max_cell = Vector2i(maxi(max_cell.x, c.x), maxi(max_cell.y, c.y))
		
	var bbox_origin := Vector2(min_cell.x * CS, min_cell.y * CS)
	var bbox_size   := Vector2((max_cell.x - min_cell.x + 1) * CS, (max_cell.y - min_cell.y + 1) * CS)
	var pivot  := bbox_origin + bbox_size / 2.0
	var angle  := ghost_rotation_steps * PI / 2.0
	
	var pdata: PlaceableData = placeable_registry.get_placeable(ghost_id)
	if not pdata or not pdata.placed_sprite: return
	var texture := pdata.placed_sprite
	
	draw_set_transform(pivot, angle)
	draw_texture(texture, -texture.get_size() / 2.0, Color(1,1,1, 1 - 0.6 * (1 - int(ghost_valid))))
	draw_set_transform(Vector2.ZERO, 0.0)

func _get_instance_cells(occupant_id: StringName) -> Array:  ## Array[Vector2i]
	var result: Array = []
	var room = grid_manager.get_room_size()
	for x in range(room.x):
		for y in range(room.y):
			var c := Vector2i(x, y)
			var cd = grid_manager.get_cell(c)
			if cd and cd.occupant_id == occupant_id:
				result.append(c)
	return result

func _is_footprint_origin(cell: Vector2i, type_id: StringName) -> bool:
	# The origin cell is the one whose instance_id encodes its own coords.
	# i.e. occupant_id == "type_id@cell.x,cell.y"
	var cd = grid_manager.get_cell(cell)
	var encoded := StringName("%s@%d,%d" % [type_id, cell.x, cell.y])
	return cd.occupant_id == encoded
