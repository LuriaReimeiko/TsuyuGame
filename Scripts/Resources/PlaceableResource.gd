extends Resource
class_name PlaceableData

## Footprint definition
## 1x1 object:  [ Vector2i(0,0) ]
## 2x1 object:   [ Vector2i(0,0), Vector2i(1,0) ]
## 2x2 object:  [ Vector2i(0,0), Vector2i(1,0), Vector2i(0,1), Vector2i(1,1) ]

# ------------------------------------------------------------------ #
#  Enums                                                             #
# ------------------------------------------------------------------ #

enum PlaceableType {
	TABLE,
	CHAIR,
	COUNTER,
	DECORATION,
}

# ------------------------------------------------------------------ #
#  Properties                                                        #
# ------------------------------------------------------------------ #

## Unique identifier. Used to re-link saved grid data to this resource.
@export var id: StringName = &""

@export var display_name: String = ""

## Icon shown in the placement palette UI.
@export var icon: Texture2D = null

## Sprite rendered on the grid when placed.
## At 32×32 per cell, a 2×1 object sprite should be 64×32 px.
@export var placed_sprite: Texture2D = null

@export var type: PlaceableType = PlaceableType.DECORATION

## Cell offsets relative to the placement origin.
## Must contain at least one entry.
@export var footprint: Array[Vector2i] = [Vector2i(0, 0)]

## Whether NPCs and the player can walk through this object's cells.
## Chairs, tables, counters: false. Decorations that are flat: true.
@export var walkable: bool = false

## Whether this object is an interest point (chair, counter).
## Interest points that are unreachable get flagged visually.
@export var is_interest_point: bool = false

## How many of this object the player can place simultaneously.
## -1 = unlimited.
@export var placement_limit: int = -1

## Gold cost to place this object (deducted on placement).
@export var cost: int = 0

# ------------------------------------------------------------------ #
#  Helpers                                                           #
# ------------------------------------------------------------------ #

## Returns the footprint with all offsets shifted so [param origin]
## is the top-left reference cell.
func get_world_footprint(origin: Vector2i) -> Array:  ## Array[Vector2i]
	var result: Array = []
	for offset in footprint:
		result.append(origin + offset)
	return result

func is_valid() -> bool:
	if id == &"":
		push_error("PlaceableData: id is empty on '%s'." % resource_path)
		return false
	if footprint.is_empty():
		push_error("PlaceableData: footprint is empty on '%s'." % id)
		return false
	return true

func get_world_footprint_rotated(origin: Vector2i, rotation_steps: int) -> Array:
	var result: Array = []
	for offset in footprint:
		result.append(origin + _rotate_offset(offset, rotation_steps))
	return result

## 90°CW Steps
static func _rotate_offset(offset: Vector2i, steps: int) -> Vector2i:
	var o := offset
	for _i in range(steps % 4):
		o = Vector2i(-o.y, o.x)
	return o
