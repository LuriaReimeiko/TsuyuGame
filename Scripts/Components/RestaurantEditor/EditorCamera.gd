extends Camera2D

## EditorCamera
## Attach to a Camera2D child of RestaurantEditor.
## Handles:
##   - Middle-mouse or Space+drag panning
##   - Elastic pan limits (resistance past boundary, snap back on release)
##   - Smooth scroll-wheel zoom
##   - Two-finger pinch zoom (distinct from two-finger swipe via InputEventMagnifyGesture)
##
## Pan limits are derived from the grid room size and updated on room_resized.
## Zoom limits are fixed constants.

# ------------------------------------------------------------------ #
#  Config                                                              #
# ------------------------------------------------------------------ #

const PAN_SOFT_MARGIN: float = 0.0
const PAN_RESISTANCE: float = 0.99

const SNAP_STIFFNESS: float = 60.0
const SNAP_DAMPING: float = 10.0

const ZOOM_STEP: float = 0.1
const ZOOM_MIN: float = 0.75
const ZOOM_MAX: float = 2.0
const ZOOM_SMOOTH_SPEED: float = 8.0

# ------------------------------------------------------------------ #
#  State                                                               #
# ------------------------------------------------------------------ #

## Soft pan limits in world space (set from room size).
var _limit_min: Vector2 = Vector2.ZERO
var _limit_max: Vector2 = Vector2.ZERO

## True while the player is actively panning.
var _is_panning: bool = false

## Mouse position at the start of a pan drag, in screen space.
var _pan_start_screen: Vector2 = Vector2.ZERO

## Camera position at the start of a pan drag.
var _pan_start_camera: Vector2 = Vector2.ZERO

## Velocity for snap-back spring (world units/sec).
var _snap_velocity: Vector2 = Vector2.ZERO

## Target zoom level (interpolated toward each frame).
var _zoom_target: float = 1.0

# ------------------------------------------------------------------ #
#  Lifecycle                                                           #
# ------------------------------------------------------------------ #

func _ready() -> void:
	_zoom_target = zoom.x
	# Limits are set by RestaurantEditor after GridManager is ready.

func _process(delta: float) -> void:
	_update_zoom(delta)
	
	if not _is_panning:
		_update_snap(delta)

func _unhandled_input(event: InputEvent) -> void:
	# ---- Pan: middle mouse or Space+left drag ----
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				_begin_pan(event.position)
			else:
				_end_pan()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(ZOOM_STEP)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(-ZOOM_STEP)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _is_panning:
			_update_pan(event.position)
	elif event is InputEventKey:
		if event.keycode == KEY_SPACE:
			if event.pressed and not event.is_echo():
				# If space is held and mouse is already down, begin pan.
				if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					_begin_pan(get_viewport().get_mouse_position())
			elif not event.pressed:
				_end_pan()
	# ---- Pinch zoom (trackpad, touchscreen) ----
	# InputEventMagnifyGesture is fired by the OS for two-finger pinch.
	# It is NOT triggered by two-finger scroll (InputEventPanGesture).
	# This is exactly the distinction requested.
	elif event is InputEventMagnifyGesture:
		# factor > 1.0 = fingers spreading (zoom in)
		# factor < 1.0 = fingers pinching (zoom out)
		_zoom_to(_zoom_target * event.factor)
		get_viewport().set_input_as_handled()
	# Two-finger swipe on trackpad fires InputEventPanGesture.
	# We intentionally do NOT handle it here so it doesn't
	# accidentally zoom. If you want two-finger swipe to pan,
	# add handling here instead.

# ------------------------------------------------------------------ #
#  Public API                                                          #
# ------------------------------------------------------------------ #

## Call this from RestaurantEditor after GridManager is ready,
## and again after room_resized.
func set_room_bounds(room_size: Vector2i) -> void:
	var room_px := Vector2(
		room_size.x * GridConstants.CELL_SIZE,
		room_size.y * GridConstants.CELL_SIZE
	)
	_limit_min = Vector2.ZERO - Vector2(PAN_SOFT_MARGIN, PAN_SOFT_MARGIN)
	_limit_max = room_px + Vector2(PAN_SOFT_MARGIN, PAN_SOFT_MARGIN)

	# Center camera on the room at startup.
	position = room_px / 2.0

# ------------------------------------------------------------------ #
#  Pan                                                                 #
# ------------------------------------------------------------------ #

func _begin_pan(screen_pos: Vector2) -> void:
	_is_panning = true
	_pan_start_screen = screen_pos
	_pan_start_camera = position
	_snap_velocity = Vector2.ZERO

func _end_pan() -> void:
	_is_panning = false
	# Spring snap-back begins in _update_snap.

func _update_pan(screen_pos: Vector2) -> void:
	# Convert screen delta to world delta (account for zoom).
	var screen_delta := screen_pos - _pan_start_screen
	var world_delta  := screen_delta / zoom.x

	var raw_pos := _pan_start_camera - world_delta
	position = _apply_resistance(raw_pos)

## Apply exponential resistance when the camera is pulled outside limits.
func _apply_resistance(raw: Vector2) -> Vector2:
	return Vector2(
		_resist_axis(raw.x, _limit_min.x, _limit_max.x),
		_resist_axis(raw.y, _limit_min.y, _limit_max.y)
	)

func _resist_axis(value: float, lo: float, hi: float) -> float:
	if value < lo:
		var excess := lo - value
		return lo - excess / (1.0 + excess * (1.0 - PAN_RESISTANCE))
	elif value > hi:
		var excess := value - hi
		return hi + excess / (1.0 + excess * (1.0 - PAN_RESISTANCE))
	return value

# ------------------------------------------------------------------ #
#  Snap-back spring                                                    #
# ------------------------------------------------------------------ #

func _update_snap(delta: float) -> void:
	var clamped := Vector2(
		clampf(position.x, _limit_min.x, _limit_max.x),
		clampf(position.y, _limit_min.y, _limit_max.y)
	)
	
	if position.is_equal_approx(clamped):
		_snap_velocity = Vector2.ZERO
		return
	
	# Critically-damped spring toward the clamped position.
	var displacement := clamped - position
	var spring_force := displacement * SNAP_STIFFNESS
	var damping_force := -_snap_velocity * SNAP_DAMPING
	
	_snap_velocity += (spring_force + damping_force) * delta
	position += _snap_velocity * delta

# ------------------------------------------------------------------ #
#  Zoom                                                                #
# ------------------------------------------------------------------ #

func _zoom_by(delta: float) -> void:
	_zoom_to(_zoom_target + delta)

func _zoom_to(target: float) -> void:
	_zoom_target = clampf(target, ZOOM_MIN, ZOOM_MAX)

func _update_zoom(delta: float) -> void:
	var current := zoom.x
	if is_equal_approx(current, _zoom_target):
		return
	var new_zoom := lerpf(current, _zoom_target, ZOOM_SMOOTH_SPEED * delta)
	zoom = Vector2(new_zoom, new_zoom)
