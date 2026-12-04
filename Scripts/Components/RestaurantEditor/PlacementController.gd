extends Node

# ------------------------------------------------------------------ #
#  Signals                                                           #
# ------------------------------------------------------------------ #

## Emitted when the player confirms a valid placement.
signal placement_confirmed(placeable: PlaceableData, footprint: Array, rotation_steps: int)

## Emitted when the player confirms an erase on one or more cells.
## Passes the full footprint of the object being removed.
signal removal_confirmed(cells: Array)  ## Array[Vector2i]

# ------------------------------------------------------------------ #
#  State                                                             #
# ------------------------------------------------------------------ #

enum InputMode { PLACE, ERASE }

var _mode: InputMode = InputMode.PLACE
var _active_placeable: PlaceableData = null

var _rotation_steps: int = 0  # 0..3

var _hovered_cell: Vector2i = Vector2i(-1, -1)

## Whether the current ghost position is valid for placement.
var _ghost_valid: bool = false
var _ghost_footprint: Array = []  ## Array[Vector2i]

# ------------------------------------------------------------------ #
#  References (set by RestaurantEditor)                              #
# ------------------------------------------------------------------ #

var grid_manager: Node = null   ## GridManager
var grid_renderer: Node2D = null  ## GridRenderer
var editor_ui: CanvasLayer = null ## EditorUI

# ------------------------------------------------------------------ #
#  Lifecycle                                                         #
# ------------------------------------------------------------------ #

func _process(_delta: float) -> void:
	_update_hover()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_handle_left_click()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if _mode == InputMode.PLACE and _active_placeable != null:
				_rotate()
			else:
				_cancel_placement()

# ------------------------------------------------------------------ #
#  Public API                                                        #
# ------------------------------------------------------------------ #

func set_active_placeable(placeable: PlaceableData) -> void:
	_active_placeable = placeable
	_rotation_steps = 0
	_mode = InputMode.PLACE

func set_erase_mode(enabled: bool) -> void:
	if enabled:
		_active_placeable = null
		_mode = InputMode.ERASE
	else:
		_mode = InputMode.PLACE

func clear_selection() -> void:
	_active_placeable = null
	_rotation_steps = 0
	_ghost_footprint = []
	if grid_renderer:
		grid_renderer.clear_ghost()

# ------------------------------------------------------------------ #
#  Hover and ghost                                                   #
# ------------------------------------------------------------------ #

func _update_hover() -> void:
	if grid_manager == null or grid_renderer == null:
		return
	
	var mouse_world: Vector2 = grid_renderer.get_global_mouse_position()
	var cell: Vector2i = GridConstants.world_to_cell(mouse_world)
	
	if cell == _hovered_cell:
		return  ## No change : skip redraw.
	_hovered_cell = cell
	
	var cellstate = grid_manager.get_cell(cell)
	var cell_valid = cellstate.state == GridConstants.CellState.EMPTY if cellstate else false
	match _mode:
		InputMode.PLACE:
			_update_place_ghost(cell)
			editor_ui.set_info(cell, cell_valid, "Place")
		InputMode.ERASE:
			_update_erase_ghost(cell)
			editor_ui.set_info(cell, cell_valid, "Erase")

func _update_place_ghost(cell: Vector2i) -> void:
	if _active_placeable == null:
		grid_renderer.clear_ghost()
		return
	
	_ghost_footprint = _active_placeable.get_world_footprint_rotated(cell, _rotation_steps)
	_ghost_valid = grid_manager.can_place(_ghost_footprint)
	grid_renderer.set_ghost(_ghost_footprint, _ghost_valid, _active_placeable.id, _rotation_steps)

func _update_erase_ghost(cell: Vector2i) -> void:
	if not grid_manager.is_in_room(cell):
		grid_renderer.clear_ghost()
		_ghost_footprint = []
		return
	
	var cd = grid_manager.get_cell(cell)
	if cd == null or cd.state != GridConstants.CellState.OCCUPIED:
		grid_renderer.clear_ghost()
		_ghost_footprint = []
		return
	
	## Highlight just the hovered cell for erase. Full footprint removal
	## is handled by GridManager.remove() which clears all matching cells.
	_ghost_footprint = [cell]
	grid_renderer.set_ghost(_ghost_footprint, true)

# ------------------------------------------------------------------ #
#  Click handling                                                    #
# ------------------------------------------------------------------ #

func _handle_left_click() -> void:
	if not grid_manager.is_in_room(_hovered_cell):
		return

	match _mode:
		InputMode.PLACE:
			_try_place()
		InputMode.ERASE:
			_try_erase()

func _rotate() -> void:
	_rotation_steps = (_rotation_steps + 1) % 4
	_update_place_ghost(_hovered_cell)

func _try_place() -> void:
	if _active_placeable == null:
		return
	if not _ghost_valid:
		return  ## Ghost is red : invalid position.
	
	var footprint := _active_placeable.get_world_footprint_rotated(_hovered_cell, _rotation_steps)
	placement_confirmed.emit(_active_placeable, footprint, _rotation_steps)
	_update_place_ghost(_hovered_cell)

func _try_erase() -> void:
	var cd = grid_manager.get_cell(_hovered_cell)
	if cd == null or cd.state != GridConstants.CellState.OCCUPIED:
		return
	
	## Collect the full footprint of the occupant so GridManager.remove()
	## clears all cells belonging to this object.
	## Since we store occupant_id per cell, find all cells sharing the same id.
	var occupant_id: StringName = cd.occupant_id
	var full_footprint: Array = _find_footprint_by_occupant(occupant_id)
	
	if full_footprint.is_empty():
		full_footprint = [_hovered_cell]
	
	removal_confirmed.emit(full_footprint)

func _cancel_placement() -> void:
	clear_selection()

# ------------------------------------------------------------------ #
#  Helpers                                                           #
# ------------------------------------------------------------------ #

## Find all cells in the current room that share [param occupant_id].
## This reconstructplacement_controllers the footprint of a multi-cell object for removal.
func _find_footprint_by_occupant(occupant_id: StringName) -> Array:  ## Array[Vector2i]
	var result: Array = []
	var room: Vector2i = grid_manager.get_room_size()
	for x in range(room.x):
		for y in range(room.y):
			var cell := Vector2i(x, y)
			var cd = grid_manager.get_cell(cell)
			if cd != null and cd.occupant_id == occupant_id:
				result.append(cell)
	return result
