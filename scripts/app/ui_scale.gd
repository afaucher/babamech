class_name UiScale
extends RefCounted
## How the 2D UI scales with the window (hangar rescale, 2026-11-28). The project stretches canvas_items / expand from a
## 1600x900 base (project.godot), so the UI scales by min(window / base) and the canvas grows on the longer axis:
## 1920x1080 and 3840x2160 draw the 1600x900 layout at 1.2x / 2.4x, ultrawide gets a wider canvas, 4:3 a taller one.
## Below the base that scale drops under 1 (1280x720: 0.8), which would draw 15 px text at 12 px. A screen that asks
## for a FLOOR (the menus: MENU_FLOOR = 1.0) gets a canvas the size of the window divided by the floor instead, so text
## never draws smaller than its nominal size and the layout gets less room (the menu adapts: FrontEnd.panel_width).
## One rule for every screen, set on the root window's content_scale_size; nothing scales per control.
## The mission keeps the base (no floor): apply(window, 0.0) / reset(window).

const BASE := Vector2i(1600, 900)
const MENU_FLOOR := 1.0      ## the menus' minimum UI scale: 15 px text is 15 px on screen at 1280x720 and 1024x768


## The canvas (content_scale_size) for a window of `window` pixels with UI scale floor `floor_scale` (0 = none).
static func canvas_for(window: Vector2i, floor_scale: float) -> Vector2i:
	if window.x <= 0 or window.y <= 0 or floor_scale <= 0.0:
		return BASE
	var s := minf(float(window.x) / BASE.x, float(window.y) / BASE.y)
	if s >= floor_scale:
		return BASE
	return Vector2i(floori(window.x / floor_scale), floori(window.y / floor_scale))


## The UI scale a canvas `canvas` gets in a `window` (stretch expand: the smaller axis ratio).
static func scale_for(window: Vector2i, canvas: Vector2) -> float:
	if canvas.x <= 0.0 or canvas.y <= 0.0:
		return 1.0
	return minf(window.x / canvas.x, window.y / canvas.y)


## Set `win`'s canvas for its current size and the floor.
static func apply(win: Window, floor_scale: float) -> void:
	if win == null:
		return
	var want := canvas_for(win.size, floor_scale)
	if win.content_scale_size != want:
		win.content_scale_size = want


static func reset(win: Window) -> void:
	if win != null and win.content_scale_size != BASE:
		win.content_scale_size = BASE


## The scale text is drawn at on `win` right now (canvas px -> screen px).
static func current(win: Window) -> float:
	return scale_for(win.size, win.get_visible_rect().size) if win != null else 1.0
