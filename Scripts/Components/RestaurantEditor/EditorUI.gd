extends CanvasLayer

## EditorUI
## The editor's UI layer. Sits above the grid on its own CanvasLayer.
## Emits signals upward to RestaurantEditor : contains no game logic.
##
## Panels:
##   Palette  : scrollable list of available PlaceableData items.
##   Toolbar  : erase toggle, confirm/exit button.
##   InfoBar  : small label showing hovered cell coords and validity.

# ------------------------------------------------------------------ #
#  Signals                                                             #
# ------------------------------------------------------------------ #

## Emitted when the player selects a placeable from the palette.
signal placeable_selected(placeable: PlaceableData)

## Emitted when the player toggles erase mode on or off.
signal erase_mode_toggled(enabled: bool)

## Emitted when the player wants to leave the editor.
signal exit_requested()

# ------------------------------------------------------------------ #
#  Node references                                                     #
# ------------------------------------------------------------------ #

@onready var palette_container: VBoxContainer = $Panel/VBox/PaletteScroll/PaletteContainer
@onready var btn_erase: Button = $Panel/VBox/Toolbar/Erase
@onready var btn_exit: Button = $Panel/VBox/Toolbar/Exit
@onready var lbl_info: Label = $InfoBar/Info

var registry: Node = null

## Preloaded palette entry scene.
const PALETTE_ENTRY_SCENE: PackedScene = preload("res://Scenes/Restaurant/PaletteEntry.tscn")

## All placeables available to the player. Populated at runtime.
## In a full implementation this list would come from an unlocks system.
## For now, load all .tres files from res://Data/Placeables/ directly.
const PLACEABLES_DIR: String = "res://Data/Placeables/"

var _erase_active: bool = false

# ------------------------------------------------------------------ #
#  Lifecycle                                                           #
# ------------------------------------------------------------------ #

func _ready() -> void:
	btn_erase.pressed.connect(_on_erase_pressed)
	btn_exit.pressed.connect(_on_exit_pressed)
	
	call_deferred("_populate_palette")

# ------------------------------------------------------------------ #
#  Public API                                                          #
# ------------------------------------------------------------------ #

## Update the info bar text. Called by PlacementController or RestaurantEditor
## each frame with current hover state.
func set_info(cell: Vector2i, valid: bool, mode_label: String) -> void:
	lbl_info.text = "Cell (%d, %d)  |  %s  |  %s" % [
		cell.x,
		cell.y,
		"Valid" if valid else "Invalid",
		mode_label
	]

func clear_info() -> void:
	lbl_info.text = ""

# ------------------------------------------------------------------ #
#  Palette                                                             #
# ------------------------------------------------------------------ #

func _populate_palette() -> void:
	while registry == null: await get_tree().process_frame
	## Clear existing entries.
	for child in palette_container.get_children():
		child.queue_free()
	
	## Load every .tres file in the placeables directory.
	var dir := DirAccess.open(PLACEABLES_DIR)
	if dir == null:
		push_warning("EditorUI: placeables directory not found at '%s'." % PLACEABLES_DIR)
		_add_placeholder_entry()
		return
	
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			var path: String = PLACEABLES_DIR + file_name
			var res: Resource = load(path)
			if res is PlaceableData and res.is_valid():
				_add_palette_entry(res)
		file_name = dir.get_next()
	dir.list_dir_end()

func _add_palette_entry(placeable: PlaceableData) -> void:
	var entry: Control = PALETTE_ENTRY_SCENE.instantiate()
	palette_container.add_child(entry)
	entry.setup(placeable)
	entry.selected.connect(_on_palette_entry_selected.bind(placeable))
	registry.add_entry(placeable)

## Shown when no .tres files exist yet : lets the editor run without assets.
func _add_placeholder_entry() -> void:
	var lbl := Label.new()
	lbl.text = "[No placeables found]\nAdd .tres files to\nres://data/placeables/"
	palette_container.add_child(lbl)

# ------------------------------------------------------------------ #
#  Button handlers                                                     #
# ------------------------------------------------------------------ #

func _on_erase_pressed() -> void:
	_erase_active = not _erase_active
	btn_erase.button_pressed = _erase_active
	erase_mode_toggled.emit(_erase_active)

func _on_exit_pressed() -> void:
	exit_requested.emit()

func _on_palette_entry_selected(placeable: PlaceableData) -> void:
	## Deactivate erase mode when a placeable is selected.
	if _erase_active:
		_erase_active = false
		btn_erase.button_pressed = false
		erase_mode_toggled.emit(false)
	
	placeable_selected.emit(placeable)
