extends TextureRect

## Swipe-to-swap AND tap-tap selection for pieces (fun-review H3 + swipe
## input 2026-12-22: the old Godot drag-drop needed a drop ONTO the neighbour
## rect; now the swipe direction alone decides the swap, like a classic
## match-3).
##
## Swipe: press a piece and drag past SWIPE_THRESHOLD in one direction; the
## dominant axis picks the neighbour (piece_swiped -> grid swaps). If the
## swap makes no match the grid animates the piece back to its own cell.
## Tap: press+release without crossing the threshold emits piece_clicked;
## the grid turns two taps into a swap.

var piece: Piece

## Logical px (a cell is 32 px): small enough to feel instant, large enough
## that finger jitter during a tap never triggers a swap.
const SWIPE_THRESHOLD := 12.0

var _press_local := Vector2.ZERO
var _pressing := false
var _swipe_sent := false

func _gui_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	var pressed := false
	var released := false
	var motion := false
	if event is InputEventScreenTouch:
		pos = event.position
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventScreenDrag:
		pos = event.position
		motion = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pos = event.position
		pressed = event.pressed
		released = not event.pressed
	elif event is InputEventMouseMotion:
		pos = event.position
		motion = true
	else:
		return
	if pressed:
		_pressing = true
		_swipe_sent = false
		_press_local = pos
		return
	if not _pressing:
		return
	# A committed swipe ignores the rest of the gesture so it can neither
	# fire a second swap nor double as a tap click on release.
	if _swipe_sent:
		if released:
			_pressing = false
			_swipe_sent = false
		return
	if motion or released:
		var delta := pos - _press_local
		if delta.length() >= SWIPE_THRESHOLD:
			_swipe_sent = true
			if piece != null:
				piece.piece_swiped.emit(piece, _swipe_dir(delta))
			return
	if released:
		_pressing = false
		# Finger did not travel far enough: a press/release inside the rect
		# is a tap; anything else (released outside) is dropped silently.
		if Rect2(Vector2.ZERO, size).has_point(pos) and piece != null:
			piece.piece_clicked.emit(piece)

## Dominant axis of the swipe -> one-cell grid step (x = column, y = row).
static func _swipe_dir(delta: Vector2) -> Vector2i:
	if absf(delta.x) >= absf(delta.y):
		return Vector2i(1 if delta.x > 0.0 else -1, 0)
	return Vector2i(0, 1 if delta.y > 0.0 else -1)
