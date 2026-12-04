extends PanelContainer

## PaletteEntry
## One row in the editor's placement palette.
## Shows the placeable's icon, name, and cost.
## Emits selected when clicked.

signal selected()

@onready var icon_rect: TextureRect = $Margin/Row/Icon
@onready var lbl_name: Label = $Margin/Row/Name
@onready var lbl_cost: Label = $Margin/Row/Cost
@onready var btn_select: Button = $Margin/Row/Place

func setup(placeable: PlaceableData) -> void:
	if placeable.icon != null:
		icon_rect.texture = placeable.icon
	
	lbl_name.text = placeable.display_name
	
	if placeable.cost > 0:
		lbl_cost.text = "%d g" % placeable.cost
	else:
		lbl_cost.text = "Free"
	
	btn_select.pressed.connect(func() -> void: selected.emit())
