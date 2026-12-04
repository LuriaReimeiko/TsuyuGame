extends Node2D

# ------------------------------------------------------------------ #
#  Children                                                          #
# ------------------------------------------------------------------ #

@onready var grid_manager: Node = $GridManager
@onready var grid_renderer: Node2D = $GridRenderer
@onready var placement_controller: Node = $PlacementController
@onready var editor_ui: CanvasLayer = $EditorUI
@onready var registry: Node = $Registry
@onready var editor_camera: Camera2D = $EditorCamera

# ------------------------------------------------------------------ #
#  Lifecycle                                                         #
# ------------------------------------------------------------------ #

func _ready() -> void:
	assert(
		GameManager.current_mode == GameManager.Mode.BUILD,
		"RestaurantEditor: loaded while GameManager is not in BUILD mode."
	)
	assert(
		SaveManager.active_slot >= 0,
		"RestaurantEditor: no active save slot."
	)
	
	_restore_from_save()
	_connect_signals()
	grid_renderer.grid_manager = grid_manager
	grid_renderer.placeable_registry = registry
	placement_controller.grid_manager = grid_manager
	placement_controller.grid_renderer = grid_renderer
	placement_controller.editor_ui = editor_ui
	editor_ui.registry = registry
	
	# Initial render after restore.
	editor_camera.set_room_bounds(grid_manager.get_room_size())
	grid_renderer.full_redraw()

func _exit_tree() -> void:
	_write_to_save()

# ------------------------------------------------------------------ #
#  Save integration                                                  #
# ------------------------------------------------------------------ #

func _restore_from_save() -> void:
	var data: Dictionary = SaveManager.get_section("grid")
	if data.is_empty(): return
	grid_manager.deserialize(data)
	_rebuild_interest_cells()
	grid_manager.force_bfs()

func _rebuild_interest_cells() -> void:
	var room = grid_manager.get_room_size()
	for x in range(room.x):
		for y in range(room.y):
			var cell := Vector2i(x, y)
			var cd = grid_manager.get_cell(cell)
			if cd == null or cd.state != GridConstants.CellState.OCCUPIED: continue
			var type_id := StringName(cd.occupant_id.split("@")[0])
			var pdata: PlaceableData = registry.get_placeable(type_id)
			if pdata and pdata.is_interest_point: grid_manager.register_interest_cell(cell)

func _write_to_save() -> void:
	SaveManager.set_section("grid", grid_manager.serialize())

# ------------------------------------------------------------------ #
#  Signal wiring                                                     #
# ------------------------------------------------------------------ #

func _connect_signals() -> void:
	grid_manager.grid_changed.connect(_on_grid_changed)
	grid_manager.unreachable_flagged.connect(_on_unreachable_flagged)
	grid_manager.room_resized.connect(_on_room_resized)
	
	placement_controller.placement_confirmed.connect(_on_placement_confirmed)
	placement_controller.removal_confirmed.connect(_on_removal_confirmed)
	
	editor_ui.placeable_selected.connect(_on_placeable_selected)
	editor_ui.exit_requested.connect(_on_exit_requested)
	editor_ui.erase_mode_toggled.connect(_on_erase_mode_toggled)

# ------------------------------------------------------------------ #
#  Signal handlers                                                     #
# ------------------------------------------------------------------ #

func _on_grid_changed(affected_cells: Array) -> void:
	grid_renderer.redraw_cells(affected_cells)

func _on_unreachable_flagged(unreachable_cells: Array) -> void:
	grid_renderer.set_unreachable_highlights(unreachable_cells)

func _on_room_resized(new_size: Vector2i) -> void:
	grid_renderer.full_redraw()
	editor_camera.set_room_bounds(new_size)

func _on_placeable_selected(placeable: PlaceableData) -> void:
	placement_controller.set_active_placeable(placeable)

func _on_erase_mode_toggled(enabled: bool) -> void:
	placement_controller.set_erase_mode(enabled)

func _on_placement_confirmed(placeable: PlaceableData, footprint: Array,  rotation_steps: int) -> void:
	var ok: bool = \
		grid_manager.place(footprint, placeable.id, placeable.walkable, placeable.is_interest_point, rotation_steps)
	if not ok:
		push_warning("RestaurantEditor: placement rejected by GridManager.")

func _on_removal_confirmed(cells: Array) -> void:
	grid_manager.remove(cells)

func _on_exit_requested() -> void:
	_write_to_save()
	EventBus.save_requested.emit()
	
	var ok: bool = GameManager.request_mode_change(GameManager.Mode.OVERWORLD)
	if not ok:
		push_error("RestaurantEditor: GameManager rejected transition to OVERWORLD.")
		return
	SceneManager.go_to(SceneManager.SceneID.OVERWORLD)
