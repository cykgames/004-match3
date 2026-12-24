class_name ThemeApplier
extends Node

## Builds and applies the per-theme visual identity: parallax background
## layers, decor sets, board frame styling, ambient FX and UI panel colors.
## Theme follows level progression (THEME_INTERVAL levels per theme) and is
## re-applied live on Events.level_changed, so themes are reachable in-game.
##
## All visuals are procedural (gradients / polygons / styleboxes): no new
## texture assets, so the APK payload is unchanged.

const ThemeDefsScript = preload("res://scripts/theme_defs.gd")
const ParallaxLayerScript = preload("res://scripts/parallax_layer.gd")
const GlowFx = preload("res://fx/glow_fx.gd")

const THEME_INTERVAL := 3
const VIEWPORT_SIZE := Vector2(216, 384)
const OVERSCAN := Vector2(24, 36)

var current_theme_index: int = 0
var _t: float = 0.0
var _layers: Array = []
var _particle_tex: Texture2D = null

var _parallax_root: Node2D
var _decor_root: Node2D
var _ambient: GPUParticles2D
var _board_frame: Panel
var _top_panel: Panel
var _bottom_panel: Panel
var _progress: ProgressBar

func _ready() -> void:
	_parallax_root = get_node_or_null("../ParallaxBG")
	_decor_root = get_node_or_null("../Decor")
	_ambient = get_node_or_null("../AmbientFX")
	if _ambient != null and not _ambient.is_in_group("ambient_fx"):
		_ambient.add_to_group("ambient_fx")
	_board_frame = get_node_or_null("../HudLayer/HBoxContainer/MarginContainer/GridBorder/BoardFrame")
	_top_panel = get_node_or_null("../HudLayer/HBoxContainer/TopBar/TopBarPanel")
	_bottom_panel = get_node_or_null("../HudLayer/HBoxContainer/BottomBar/BottomBarPanel")
	_progress = get_node_or_null("../HudLayer/HBoxContainer/TopBar/HBoxContainer/MarginContainer/CurrentLevelProgress")
	if Events.has_signal("level_changed"):
		Events.level_changed.connect(_on_level_changed)
	# game.tscn is always a fresh game (level 1); game_ui.gd also emits
	# level_changed(1) to normalize. Use level 1 here for determinism.
	apply_theme(theme_for_level(1))

func theme_for_level(level: int) -> int:
	return ((maxi(1, level) - 1) / THEME_INTERVAL) % ThemeDefsScript.theme_count()

func _on_level_changed(level: int) -> void:
	apply_theme(theme_for_level(level))

func apply_theme(index: int) -> void:
	var idx := posmod(index, ThemeDefsScript.theme_count())
	# Same-index guard: the theme is already applied — keep node IDs stable
	# and skip rebuild churn (level_changed fires on every new game).
	if idx == current_theme_index and not _layers.is_empty():
		return
	current_theme_index = idx
	var def: Dictionary = ThemeDefsScript.get_theme(idx)
	_rebuild_parallax(def)
	_rebuild_decor(def)
	_apply_frame(def)
	_apply_ambient(def)
	_apply_ui(def)

## Live canvas size (stretch "expand" aware); design size as fallback.
func _viewport_size() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		var r := vp.get_visible_rect()
		if r.size.x > 0.0 and r.size.y > 0.0:
			return r.size
	return VIEWPORT_SIZE

func _process(delta: float) -> void:
	# Idle drift: value-type math only, zero per-frame allocation.
	_t += delta
	for l in _layers:
		var f: float = l.parallax_factor
		var amp: float = 1.5 + f * 5.0
		l.position = l.base_position + Vector2(sin(_t * (0.3 + f * 0.5) + f * 9.0) * amp, 0.0)

# ------------------------------------------------------------- parallax ---

func _rebuild_parallax(def: Dictionary) -> void:
	if _parallax_root == null:
		return
	_clear_children(_parallax_root)
	_layers.clear()
	for ldef in def["layers"]:
		var layer: Node2D = ParallaxLayerScript.new()
		layer.name = str(ldef["name"])
		layer.parallax_factor = float(ldef["parallax"])
		layer.layer_kind = str(ldef["kind"])
		layer.set_meta("layer_kind", str(ldef["kind"]))
		layer.base_position = Vector2.ZERO
		_build_layer_visual(layer, ldef)
		_parallax_root.add_child(layer)
		_layers.append(layer)

func _build_layer_visual(layer: Node2D, ldef: Dictionary) -> void:
	var kind := str(ldef["kind"])
	var vp := _viewport_size()
	if kind == "gradient":
		var grad := Gradient.new()
		grad.colors = PackedColorArray([ldef["color_a"], ldef["color_b"]])
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.fill = GradientTexture2D.FILL_LINEAR
		tex.fill_from = Vector2(0.5, 0.0)
		tex.fill_to = Vector2(0.5, 1.0)
		tex.width = 4
		tex.height = 64
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.size = vp + OVERSCAN * 2.0
		tr.position = -OVERSCAN
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(tr)
		# VFX pass: soft moonlight haze (one additive sprite). z_index 0 +
		# tree order keeps it above the gradient but BEHIND the silhouette
		# layers and the board; it drifts with the parallax layer.
		var moon := GlowFx.halo2d(Color(1.0, 0.87, 0.60, 0.10), 130.0)
		moon.z_index = 0
		moon.position = Vector2(vp.x * 0.74, vp.y * 0.16)
		layer.add_child(moon)
		# VFX pass 2: star field (one cached texture, one sprite) + a second
		# tighter moon-glow core. Both static children of the parallax layer.
		var stars := TextureRect.new()
		stars.texture = _star_texture()
		stars.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stars.stretch_mode = TextureRect.STRETCH_SCALE
		stars.size = vp + OVERSCAN * 2.0
		stars.position = -OVERSCAN
		stars.modulate = Color(1, 1, 1, 0.55)
		stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(stars)
		var core := GlowFx.halo2d(Color(1.0, 0.92, 0.70, 0.16), 56.0)
		core.z_index = 0
		core.position = Vector2(vp.x * 0.74, vp.y * 0.16)
		layer.add_child(core)
	elif kind == "silhouette":
		var poly := Polygon2D.new()
		poly.color = ldef["color"]
		var hill_seed := float(ldef.get("hill_seed", 1.0))
		var base_y := float(ldef.get("hill_base", 250.0))
		var w := vp.x + OVERSCAN.x * 2.0
		var steps := 12
		var pts := PackedVector2Array()
		pts.append(Vector2(-OVERSCAN.x, vp.y + OVERSCAN.y))
		for i in range(steps + 1):
			var x := -OVERSCAN.x + w * float(i) / float(steps)
			var y := base_y + sin(x * 0.045 + hill_seed) * 18.0 + sin(x * 0.013 + hill_seed * 2.7) * 26.0
			pts.append(Vector2(x, y))
		pts.append(Vector2(vp.x + OVERSCAN.x, vp.y + OVERSCAN.y))
		poly.polygon = pts
		layer.add_child(poly)
	elif kind == "band":
		var rect := ColorRect.new()
		rect.color = ldef["color"]
		rect.position = Vector2(-OVERSCAN.x, float(ldef.get("band_y", 300.0)))
		rect.size = Vector2(vp.x + OVERSCAN.x * 2.0, float(ldef.get("band_h", 60.0)))
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(rect)
		# VFX pass 2: soft fog band — one additive glow sprite stretched
		# across the band so hard ColorRect edges read as drifting mist.
		var fog := GlowFx.halo2d(Color(ldef["color"].r, ldef["color"].g,
			ldef["color"].b, 0.10), 90.0)
		fog.z_index = 0
		fog.position = Vector2(vp.x * 0.5, float(ldef.get("band_y", 300.0)) + float(ldef.get("band_h", 60.0)) * 0.5)
		fog.scale = Vector2(vp.x / 40.0, float(ldef.get("band_h", 60.0)) / 26.0)
		layer.add_child(fog)

## VFX pass 2: cached procedural star field (deterministic hash scatter,
## generated once per process; reused by every gradient layer rebuild).
static var _stars: Texture2D = null

func _star_texture() -> Texture2D:
	if _stars != null:
		return _stars
	var w := 108
	var h := 192
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261224
	for i in range(90):
		var x := rng.randi_range(0, w - 1)
		var y := rng.randi_range(0, int(h * 0.72))
		var b := rng.randf_range(0.35, 1.0)
		var big := rng.randf() < 0.12
		img.set_pixel(x, y, Color(b, b, minf(1.0, b * 1.05), b))
		if big:
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := clampi(x + d.x, 0, w - 1)
				var ny := clampi(y + d.y, 0, h - 1)
				img.set_pixel(nx, ny, Color(b * 0.45, b * 0.45, b * 0.5, b * 0.45))
	_stars = ImageTexture.create_from_image(img)
	return _stars

# ----------------------------------------------------------------- decor ---

func _rebuild_decor(def: Dictionary) -> void:
	if _decor_root == null:
		return
	_clear_children(_decor_root)
	for ddef in def["decor"]:
		var node := _build_decor(ddef)
		if node == null:
			continue
		node.name = str(ddef["name"])
		node.set_meta("decor_kind", str(ddef["kind"]))
		_decor_root.add_child(node)

func _build_decor(ddef: Dictionary) -> Node2D:
	var kind := str(ddef["kind"])
	var color: Color = ddef["color"]
	var root := Node2D.new()
	root.position = ddef["pos"]
	match kind:
		"disc":
			root.add_child(_circle_poly(color, float(ddef.get("radius", 12.0)), 16))
		"web":
			root.add_child(_web_node(color, float(ddef.get("radius", 40.0)), int(ddef.get("corner", 0))))
		"bats":
			for i in range(3):
				var bat := _bat_poly(color)
				bat.position = Vector2(14.0 * float(i) - 14.0, 8.0 * float(i % 2))
				root.add_child(bat)
		"lollipop":
			var stick := ColorRect.new()
			stick.color = Color(0.95, 0.93, 0.88)
			stick.size = Vector2(2.0, 26.0)
			stick.position = Vector2(-1.0, 0.0)
			stick.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(stick)
			var head := _circle_poly(color, float(ddef.get("radius", 11.0)), 12)
			root.add_child(head)
		"arch":
			root.add_child(_arch_poly(color, float(ddef.get("radius", 28.0))))
		"tombstone":
			root.add_child(_tomb_poly(color, float(ddef.get("radius", 10.0))))
		"fence":
			var rail := ColorRect.new()
			rail.color = color
			rail.size = Vector2(180.0, 3.0)
			rail.position = Vector2(-90.0, -8.0)
			rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
			root.add_child(rail)
			for i in range(6):
				var plank := ColorRect.new()
				plank.color = color
				plank.size = Vector2(4.0, 18.0)
				plank.position = Vector2(-84.0 + 34.0 * float(i), -10.0)
				plank.mouse_filter = Control.MOUSE_FILTER_IGNORE
				root.add_child(plank)
		_:
			return null
	return root

func _circle_poly(color: Color, radius: float, segments: int) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = color
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	poly.polygon = pts
	return poly

## Bat silhouette: body + two spread wings (13-point polygon). The old
## radius-3px circles read as dots, not bats (critique 1 LOW-4).
func _bat_poly(color: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = color
	poly.polygon = PackedVector2Array([
		Vector2(0, -2), Vector2(2, -1), Vector2(4, -3), Vector2(6, -1),
		Vector2(5, 1), Vector2(3, 0), Vector2(1, 2), Vector2(-1, 2),
		Vector2(-3, 0), Vector2(-5, 1), Vector2(-6, -1), Vector2(-4, -3),
		Vector2(-2, -1),
	])
	return poly

func _web_node(color: Color, radius: float, corner: int) -> Node2D:
	# Corner spider web: radial spokes + concentric arc bands (Line2D).
	var root := Node2D.new()
	if corner == 2:
		root.rotation = PI
	var start_a := 0.0
	var end_a := PI * 0.5
	for i in range(4):
		var a := start_a + (end_a - start_a) * float(i) / 3.0
		var spoke := Line2D.new()
		spoke.default_color = color
		spoke.width = 1.0
		spoke.points = PackedVector2Array([Vector2.ZERO, Vector2(cos(a), sin(a)) * radius])
		root.add_child(spoke)
	for r in [radius * 0.45, radius * 0.75, radius]:
		var arc := Line2D.new()
		arc.default_color = color
		arc.width = 1.0
		var pts := PackedVector2Array()
		for i in range(9):
			var a := start_a + (end_a - start_a) * float(i) / 8.0
			pts.append(Vector2(cos(a), sin(a)) * float(r))
		arc.points = pts
		root.add_child(arc)
	return root

func _arch_poly(color: Color, radius: float) -> Polygon2D:
	# Thick semicircular band (outer arc + reversed inner arc).
	var poly := Polygon2D.new()
	poly.color = color
	var inner := radius - 5.0
	var steps := 10
	var pts := PackedVector2Array()
	for i in range(steps + 1):
		var a := PI + PI * float(i) / float(steps)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	for i in range(steps + 1):
		var a := TAU - PI * float(i) / float(steps)
		pts.append(Vector2(cos(a), sin(a)) * inner)
	poly.polygon = pts
	return poly

func _tomb_poly(color: Color, radius: float) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.color = color
	var steps := 8
	var pts := PackedVector2Array()
	pts.append(Vector2(-radius, 16.0))
	pts.append(Vector2(-radius, 0.0))
	for i in range(steps + 1):
		var a := PI + PI * float(i) / float(steps)
		pts.append(Vector2(cos(a) * radius, sin(a) * radius))
	pts.append(Vector2(radius, 16.0))
	poly.polygon = pts
	return poly

# ------------------------------------------------------- frame / ambient ---

func _apply_frame(def: Dictionary) -> void:
	if _board_frame == null:
		return
	var f: Dictionary = def["frame"]
	var sb := StyleBoxFlat.new()
	sb.bg_color = f["bg_color"]
	sb.border_color = f["border_color"]
	sb.set_border_width_all(int(f["border_width"]))
	var r := int(f["corner_radius"])
	sb.corner_radius_top_left = r
	sb.corner_radius_top_right = r
	sb.corner_radius_bottom_left = r
	sb.corner_radius_bottom_right = r
	# VFX pass 2: subtle shared-grain overlay on the frame (one cached
	# texture, one child node created once) so the board reads as
	# wood/stone, not flat paint. StyleBoxFlat stays for the w5 fingerprint.
	var dt := GlowFx.detail_texture()
	if dt != null and _board_frame.get_node_or_null("FrameGrain") == null:
		var grain := TextureRect.new()
		grain.name = "FrameGrain"
		grain.texture = dt
		grain.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		grain.stretch_mode = TextureRect.STRETCH_TILE
		grain.set_anchors_preset(Control.PRESET_FULL_RECT)
		grain.modulate = Color(1.0, 1.0, 1.0, 0.10)
		grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_board_frame.add_child(grain)
	_board_frame.add_theme_stylebox_override("panel", sb)

func _apply_ambient(def: Dictionary) -> void:
	if _ambient == null:
		return
	var a: Dictionary = def["ambient"]
	var vp := _viewport_size()
	_ambient.name = str(a["name"])
	_ambient.position = Vector2(vp.x * 0.5, vp.y * 0.55)
	# VFX pass: ambient motes render as soft additive glow (shared kit
	# texture + one shared ADD material); scale is texture-width aware so
	# motes stay ~8-20px whatever the source texture is.
	if _ambient.texture == null:
		if _particle_tex == null:
			_particle_tex = GlowFx.glow_texture()
			if _particle_tex == null:
				_particle_tex = _dot_texture(8)
		_ambient.texture = _particle_tex
	if _ambient.material == null:
		var am := CanvasItemMaterial.new()
		am.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_ambient.material = am
	# amount/lifetime are emitter (GPUParticles2D) properties, not material.
	_ambient.amount = int(a["amount"])
	_ambient.lifetime = float(a["lifetime"])
	var pm := _ambient.process_material as ParticleProcessMaterial
	if pm == null:
		pm = ParticleProcessMaterial.new()
		_ambient.process_material = pm
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 180.0
	pm.gravity = a["gravity"]
	pm.initial_velocity_min = float(a["velocity"]) * 0.4
	pm.initial_velocity_max = float(a["velocity"])
	pm.color = a["color"]
	var tex_w := maxf(1.0, float(_particle_tex.get_width()))
	pm.scale_min = 8.0 / tex_w
	pm.scale_max = 20.0 / tex_w
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(vp.x * 0.45, vp.y * 0.45, 0.0)

## Shared procedural soft-dot particle texture (no binary asset needed).
func _dot_texture(size_px: int) -> Texture2D:
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(size_px - 1) / 2.0
	var r := float(size_px) / 2.0
	for y in size_px:
		for x in size_px:
			var d := Vector2(float(x) - c, float(y) - c).length()
			if d <= r:
				img.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d / r, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

# --------------------------------------------------------------------- UI ---

func _apply_ui(def: Dictionary) -> void:
	var u: Dictionary = def["ui"]
	if _top_panel != null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = u["topbar_bg"]
		sb.border_color = u["accent"]
		sb.border_width_bottom = 2
		_top_panel.add_theme_stylebox_override("panel", sb)
	if _bottom_panel != null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = u["bottombar_bg"]
		sb.border_color = u["accent"]
		sb.border_width_top = 2
		_bottom_panel.add_theme_stylebox_override("panel", sb)
	if _progress != null:
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.35)
		bg.corner_radius_top_left = 3
		bg.corner_radius_top_right = 3
		bg.corner_radius_bottom_left = 3
		bg.corner_radius_bottom_right = 3
		_progress.add_theme_stylebox_override("background", bg)
		var fill := StyleBoxFlat.new()
		fill.bg_color = u["progress_fill"]
		fill.corner_radius_top_left = 3
		fill.corner_radius_top_right = 3
		fill.corner_radius_bottom_left = 3
		fill.corner_radius_bottom_right = 3
		_progress.add_theme_stylebox_override("fill", fill)

# ----------------------------------------------------------------- utils ---

func _clear_children(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.free()
