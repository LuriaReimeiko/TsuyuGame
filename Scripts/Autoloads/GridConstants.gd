extends Node

# ------------------------------------------------------------------ #
#  Cell dimensions                                                     #
# ------------------------------------------------------------------ #

## Size of one grid cell in pixels. All placement and rendering math
## derives from this. Change this if the art direction changes.
const CELL_SIZE: int = 32

## Convenience: half cell, useful for centering objects on a cell.
const CELL_HALF: int = CELL_SIZE / 2

# ------------------------------------------------------------------ #
#  Room bounds                                                         #
# ------------------------------------------------------------------ #

## Room size the player starts with (in cells).
const ROOM_START_W: int = 8
const ROOM_START_H: int = 6

## Maximum room size reachable through upgrades (in cells).
const ROOM_MAX_W: int = 16
const ROOM_MAX_H: int = 12

# ------------------------------------------------------------------ #
#  Cell State                                                          #
# ------------------------------------------------------------------ #

enum CellState {
	OUT_OF_BOUNDS,  ## Outside the currently unlocked room.
	EMPTY,          ## Inside room, nothing placed.
	OCCUPIED,       ## Something is placed here.
}

# ------------------------------------------------------------------ #
#  Coordinate helpers                                                  #
# ------------------------------------------------------------------ #

## Convert a grid cell position to world pixel position (top-left of cell).
func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * CELL_SIZE, cell.y * CELL_SIZE)

## Convert a grid cell position to the world pixel position at cell center.
func cell_to_world_center(cell: Vector2i) -> Vector2:
	return Vector2(cell.x * CELL_SIZE + CELL_HALF, cell.y * CELL_SIZE + CELL_HALF)

## Convert a world pixel position to the nearest grid cell.
func world_to_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(
		int(world_pos.x) / CELL_SIZE,
		int(world_pos.y) / CELL_SIZE
	)
