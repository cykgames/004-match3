extends Node

## W5 polish structural-fingerprint tests for 004-match3.
##
## Proves the polish work is GENUINE content, not color swaps:
##   1. SCRIPT_PARSE gate: every touched/added .gd script loads and can
##      instantiate.
##   2. Theme fingerprints: for each of the 3 themes, capture the
##      background parallax layer set (names + parallax factors + kinds),
##      the decor node set (names + kinds), the board frame StyleBox
##      structural params (corner radius / border width), the ambient FX
##      node (name + particle amount) and the UI panel styling. Themes
##      must be STRUCTURALLY distinct pairwise (different node names,
##      different layer compositions, different parallax factor tuples,
##      different frame geometry) -- not merely different colors.
##   3. FX pooling: FxPool pre-allocates a bounded pool; over-spawning
##      bursts/labels must NOT grow the node count (reuse), and pooled
##      labels must hide themselves when idle.
##   4. UI hierarchy: top/bottom bar panels with styled borders, progress
##      bar with a custom rounded fill stylebox, press-feedback script on
##      all bottom-bar buttons.
##   5. Theme reachability: theme_for_level() maps level progression to
##      themes, and Events.level_changed re-applies the theme in-game.
##   6. match3_core.gd is pinned VERBATIM upstream: MD5 must match.
##
## Run: godot --headless --path . res://tools/w5_polish_test.tscn

const GamePrefab = preload("res://scenes/game.tscn")

const TOUCHED_SCRIPTS := [
	"res://scripts/theme_defs.gd",
	"res://scripts/parallax_layer.gd",
	"res://scripts/theme_applier.gd",
	"res://scripts/fx_pool.gd",
	"res://scripts/floating_score_label.gd",
	"res://scripts/button_feedback.gd",
	"res://scripts/piece_group_tweener.gd",
	"res://scripts/grid.gd",
	"res://scripts/game_ui.gd",
	"res://scripts/score_manager.gd",
	"res://scripts/globals/events.gd",
]

## Pinned MD5 of scripts/standalone/match3_core.gd (upstream verbatim).
const MATCH3_CORE_MD5 := "f610b71f878036f844aafcdce8503ae4"

const THEME_COUNT := 3

var _passed := 0
var _failed := 0
var game: Node = null

func _ready():
	await _run_all()
	print("W5_POLISH SUMMARY: passed=%d failed=%d" % [_passed, _failed])
	print("W5_POLISH PASS" if _failed == 0 else "W5_POLISH FAIL")
	get_tree().quit(0 if _failed == 0 else 1)

func _check(name: String, cond: bool) -> void:
	if cond:
		_passed += 1
		print("  ok: " + name)
	else:
		_failed += 1
		print("  FAIL: " + name)

func _run_all():
	_test_script_parse_gate()
	_test_match3_core_pin()
	await _test_game_scene()

# ---------------------------------------------------------------- gate ----

func _test_script_parse_gate():
	for path in TOUCHED_SCRIPTS:
		var s = load(path)
		var ok := s != null
		if ok and s is GDScript:
			ok = s.can_instantiate()
		_check("script parses+instantiates: " + path.get_file(), ok)

func _test_match3_core_pin():
	var md5 := FileAccess.get_md5("res://scripts/standalone/match3_core.gd")
	_check("match3_core.gd MD5 pinned (verbatim upstream)", md5 == MATCH3_CORE_MD5)

# ---------------------------------------------------------- game scene ----

func _test_game_scene():
	game = GamePrefab.instantiate()
	add_child(game)
	var grid = game.get_node_or_null("CanvasGroup/Grid")
	if grid == null:
		_check("game scene has grid", false)
		return
	# Time-based budget (wall clock), not a frame count: headless frame rate
	# varies (~148 fps measured) and cascade depth is random, so a fixed
	# frame cap is flaky. 30 s is ~3.6x the measured worst-case idle time.
	var t0 := Time.get_ticks_msec()
	while grid.action_locked and Time.get_ticks_msec() - t0 < 30000:
		await get_tree().process_frame
	_check("game scene reaches idle", not grid.action_locked)

	var applier = game.get_node_or_null("ThemeApplier")
	_check("ThemeApplier node exists", applier != null)
	var fx = game.get_node_or_null("CanvasGroup/Grid/FxPool")
	_check("FxPool node exists", fx != null)

	if applier != null:
		await _test_theme_fingerprints(applier)
		await _test_theme_reachability(applier)
		await _test_same_index_guard(applier)
		await _test_bat_shape(applier)
	if fx != null:
		await _test_label_delivery(fx)
		await _test_fx_pool(fx)
		await _test_fx_draw_sources(fx)
		await _test_audio_pool_reset(fx)
	_test_label_prefab_clean()
	_test_ui_hierarchy()

# ------------------------------------------------- theme fingerprints ----

func _capture_fingerprint(applier) -> Dictionary:
	var fp := {"layers": [], "decor": [], "frame": {}, "ambient": {}, "ui": {}}
	var par = game.get_node_or_null("ParallaxBG")
	if par != null:
		for c in par.get_children():
			fp["layers"].append({
				"name": str(c.name),
				"parallax": float(c.get("parallax_factor")),
				"kind": str(c.get_meta("layer_kind", "")),
				"coverage": _widest(c),
			})
	var decor = game.get_node_or_null("Decor")
	if decor != null:
		for c in decor.get_children():
			fp["decor"].append({
				"name": str(c.name),
				"kind": str(c.get_meta("decor_kind", "")),
				"aabb": _decor_global_aabb(c),
			})
	var bf = game.get_node_or_null("HudLayer/HBoxContainer/MarginContainer/GridBorder/BoardFrame")
	if bf != null:
		var sb: StyleBox = bf.get_theme_stylebox("panel")
		if sb != null:
			var flat := sb as StyleBoxFlat
			if flat != null:
				fp["frame"] = {
					"radius": flat.corner_radius_top_left,
					"border": flat.border_width_bottom,
					"border_color": flat.border_color,
					"bg_color": flat.bg_color,
				}
	var amb = get_tree().get_first_node_in_group("ambient_fx")
	if amb != null:
		# amount/lifetime are GPUParticles2D emitter properties; gravity and
		# color come from the process material. texture proves a drawable
		# particle source exists (2D particles render via `texture`).
		var amb_gpu := amb as GPUParticles2D
		var amb_pm := amb_gpu.process_material as ParticleProcessMaterial
		fp["ambient"] = {
			"name": str(amb.name),
			"amount": int(amb.amount),
			"lifetime": float(amb.lifetime),
			"gravity": amb_pm.gravity if amb_pm != null else Vector3.INF,
			"color": amb_pm.color if amb_pm != null else Color.MAGENTA,
			"has_texture": amb_gpu != null and amb_gpu.texture != null,
		}
	var top_panel = game.get_node_or_null("HudLayer/HBoxContainer/TopBar/TopBarPanel")
	var bot_panel = game.get_node_or_null("HudLayer/HBoxContainer/BottomBar/BottomBarPanel")
	if top_panel != null and bot_panel != null:
		var tsb: StyleBox = top_panel.get_theme_stylebox("panel")
		var bsb: StyleBox = bot_panel.get_theme_stylebox("panel")
		var tf := tsb as StyleBoxFlat
		var bf2 := bsb as StyleBoxFlat
		var prog = game.get_node_or_null("HudLayer/HBoxContainer/TopBar/HBoxContainer/MarginContainer/CurrentLevelProgress")
		var pf := (prog.get_theme_stylebox("fill") as StyleBoxFlat) if prog != null else null
		fp["ui"] = {
			"top_border": tf.border_width_bottom if tf != null else -1,
			"bottom_border": bf2.border_width_top if bf2 != null else -1,
			"top_bg": tf.bg_color if tf != null else Color.MAGENTA,
			"top_accent": tf.border_color if tf != null else Color.MAGENTA,
			"bot_bg": bf2.bg_color if bf2 != null else Color.MAGENTA,
			"bot_accent": bf2.border_color if bf2 != null else Color.MAGENTA,
			"fill": pf.bg_color if pf != null else Color.MAGENTA,
		}
	return fp

# Widest visual extent (px) under a layer node, ignoring position: proves
# the layer covers the viewport width under stretch "expand".
func _widest(n: Node) -> float:
	var w := 0.0
	if n is ColorRect or n is TextureRect:
		w = max(w, n.size.x)
	elif n is Polygon2D:
		var ppts: PackedVector2Array = n.polygon
		if not ppts.is_empty():
			var pmn := ppts[0].x
			var pmx := ppts[0].x
			for p in ppts:
				pmn = min(pmn, p.x)
				pmx = max(pmx, p.x)
			w = max(w, pmx - pmn)
	elif n is Line2D:
		var pts: PackedVector2Array = n.points
		if not pts.is_empty():
			var mn := pts[0].x
			var mx := pts[0].x
			for p in pts:
				mn = min(mn, p.x)
				mx = max(mx, p.x)
			w = max(w, mx - mn)
	for c in n.get_children():
		w = max(w, _widest(c))
	return w

# Global-space AABB of a decor subtree (handles rotated web corners via
# each node's global transform).
func _decor_global_aabb(root: Node2D) -> Rect2:
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	var found := false
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem:
			var lr := Rect2()
			if n is Polygon2D:
				var ppts: PackedVector2Array = n.polygon
				if not ppts.is_empty():
					var qmn: Vector2 = ppts[0]
					var qmx: Vector2 = ppts[0]
					for p in ppts:
						qmn = qmn.min(p)
						qmx = qmx.max(p)
					lr = Rect2(qmn, qmx - qmn)
			elif n is ColorRect or n is TextureRect:
				lr = Rect2(Vector2.ZERO, n.size)
			elif n is Line2D:
				var pts: PackedVector2Array = n.points
				if not pts.is_empty():
					var pmn: Vector2 = pts[0]
					var pmx: Vector2 = pts[0]
					for p in pts:
						pmn = pmn.min(p)
						pmx = pmx.max(p)
					lr = Rect2(pmn, pmx - pmn)
			if lr.size.x > 0.0 or lr.size.y > 0.0:
				var gt: Transform2D = (n as CanvasItem).get_global_transform()
				var corners := [lr.position, Vector2(lr.end.x, lr.position.y), Vector2(lr.position.x, lr.end.y), lr.end]
				for cp in corners:
					var gp: Vector2 = gt * cp
					mn = mn.min(gp)
					mx = mx.max(gp)
					found = true
		for c in n.get_children():
			stack.push_back(c)
	if not found:
		return Rect2()
	return Rect2(mn, mx - mn)

func _layer_names(fp: Dictionary) -> Array:
	var out: Array = []
	for l in fp["layers"]:
		out.append(l["name"])
	return out

func _parallax_tuple(fp: Dictionary) -> Array:
	var out: Array = []
	for l in fp["layers"]:
		out.append(l["parallax"])
	return out

func _decor_names(fp: Dictionary) -> Array:
	var out: Array = []
	for d in fp["decor"]:
		out.append(d["name"])
	return out

func _decor_kinds(fp: Dictionary) -> Array:
	var out: Array = []
	for d in fp["decor"]:
		out.append(d["kind"])
	return out

func _frame_tuple(fp: Dictionary) -> Array:
	var f: Dictionary = fp["frame"]
	return [f.get("radius", -1), f.get("border", -1)]

func _test_theme_fingerprints(applier) -> void:
	var fps: Array = []
	for i in THEME_COUNT:
		applier.apply_theme(i)
		await get_tree().process_frame
		await get_tree().process_frame
		fps.append(_capture_fingerprint(applier))

	# Per-theme structural sanity.
	var top_bar = game.get_node_or_null("HudLayer/HBoxContainer/TopBar")
	var bot_bar = game.get_node_or_null("HudLayer/HBoxContainer/BottomBar")
	var vp_size := get_viewport().get_visible_rect().size
	for i in THEME_COUNT:
		var fp: Dictionary = fps[i]
		_check("theme %d has >=2 parallax layers" % i, fp["layers"].size() >= 2)
		_check("theme %d has >=3 decor nodes" % i, fp["decor"].size() >= 3)
		_check("theme %d layer names unique" % i, _unique(_layer_names(fp)))
		_check("theme %d decor names unique" % i, _unique(_decor_names(fp)))
		var par_ok := true
		for p in _parallax_tuple(fp):
			if not (p > 0.0 and p <= 1.0):
				par_ok = false
		_check("theme %d parallax factors in (0,1]" % i, par_ok)
		_check("theme %d frame stylebox captured" % i, not fp["frame"].is_empty())
		_check("theme %d ambient FX captured" % i, str(fp["ambient"].get("name", "")) != "")
		# HIGH regression: every decor node must sit inside the visible band
		# between the opaque TopBar and BottomBar (occlusion at base layout).
		if top_bar != null and bot_bar != null:
			var band_top: float = top_bar.get_global_rect().end.y
			var band_bot: float = bot_bar.get_global_rect().position.y
			for d in fp["decor"]:
				var a: Rect2 = d["aabb"]
				_check("theme %d decor %s inside visible band" % [i, d["name"]],
					a.size != Vector2.ZERO
					and a.position.y >= band_top
					and a.end.y <= band_bot
					and a.position.x >= 0.0
					and a.end.x <= vp_size.x)
		# MEDIUM regression: layers must cover the (stretched) viewport width.
		var max_cov := 0.0
		for l in fp["layers"]:
			max_cov = max(max_cov, float(l["coverage"]))
		_check("theme %d layers cover viewport width (%.0f >= %.0f)" % [i, max_cov, vp_size.x],
			max_cov >= vp_size.x)

	# Pairwise structural distinctness (NOT color-only).
	for a in THEME_COUNT:
		for b in range(a + 1, THEME_COUNT):
			_check("themes %d/%d layer name sets differ" % [a, b],
				_layer_names(fps[a]) != _layer_names(fps[b]))
			_check("themes %d/%d parallax tuples differ" % [a, b],
				_parallax_tuple(fps[a]) != _parallax_tuple(fps[b]))
			_check("themes %d/%d layer kind tuples differ" % [a, b],
				_layer_kinds(fps[a]) != _layer_kinds(fps[b]))
			_check("themes %d/%d decor name sets differ" % [a, b],
				_decor_names(fps[a]) != _decor_names(fps[b]))
			_check("themes %d/%d decor kind sets differ" % [a, b],
				_decor_kinds(fps[a]) != _decor_kinds(fps[b]))
			_check("themes %d/%d frame geometry differs" % [a, b],
				_frame_tuple(fps[a]) != _frame_tuple(fps[b]))
			# Color-swap resistance: frame + ambient + UI palette must also
			# differ, so a pure recolor of one theme cannot pass the gate.
			_check("themes %d/%d frame colors differ" % [a, b],
				_frame_colors(fps[a]) != _frame_colors(fps[b]))
			_check("themes %d/%d ambient params differ" % [a, b],
				_ambient_tuple(fps[a]) != _ambient_tuple(fps[b]))
			_check("themes %d/%d UI palette differs" % [a, b],
				_ui_tuple(fps[a]) != _ui_tuple(fps[b]))
			_check("themes %d/%d ambient FX differ" % [a, b],
				fps[a]["ambient"].get("name", "") != fps[b]["ambient"].get("name", ""))

	# Restore theme 0 for downstream tests.
	applier.apply_theme(0)
	await get_tree().process_frame

func _unique(arr: Array) -> bool:
	var seen := {}
	for x in arr:
		if seen.has(x):
			return false
		seen[x] = true
	return true

# ---------------------------------------------------- theme reachability --

func _test_theme_reachability(applier) -> void:
	_check("theme_for_level(1) == 0", applier.theme_for_level(1) == 0)
	_check("theme_for_level(3) == 0", applier.theme_for_level(3) == 0)
	_check("theme_for_level(4) == 1", applier.theme_for_level(4) == 1)
	_check("theme_for_level(7) == 2", applier.theme_for_level(7) == 2)
	_check("theme_for_level(10) == 0", applier.theme_for_level(10) == 0)
	# In-game reachability: level_changed signal re-applies the theme.
	if not Events.has_signal("level_changed"):
		_check("Events.level_changed signal exists", false)
		return
	Events.level_changed.emit(4)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("level_changed(4) applies theme 1", applier.current_theme_index == 1)
	Events.level_changed.emit(7)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("level_changed(7) applies theme 2", applier.current_theme_index == 2)
	applier.apply_theme(0)
	await get_tree().process_frame

# ------------------------------------------------------------- FX pool ----

func _count_nodes(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count_nodes(ch)
	return c

func _count_of_type(n: Node, type: String) -> int:
	var c := 0
	if type == "GPUParticles2D":
		if n is GPUParticles2D:
			c += 1
	else:
		if n.get_class() == type:
			c += 1
	for ch in n.get_children():
		c += _count_of_type(ch, type)
	return c

func _test_fx_pool(fx) -> void:
	var max_bursts: int = int(fx.get("MAX_BURSTS"))
	var max_labels: int = int(fx.get("MAX_LABELS"))
	_check("FX budget constants positive", max_bursts > 0 and max_labels > 0)
	var before := _count_nodes(fx)
	# Over-spawn: 4x the budgets. Pool must reuse, never grow.
	for i in range(max_bursts * 4):
		fx.spawn_burst(Vector2(30 + (i % 5) * 30, 60 + (i % 7) * 30), Color(1, 0.6, 0.2), 1.0)
	for i in range(max_labels * 4):
		fx.spawn_label("+%d" % (10 + i), Vector2(60, 80 + (i % 4) * 20), i % 5)
	var after := _count_nodes(fx)
	_check("pool does not grow on over-spawn (%d -> %d)" % [before, after], after == before)
	_check("burst nodes <= MAX_BURSTS", _count_of_type(fx, "GPUParticles2D") <= max_bursts)
	var label_nodes := 0
	for c in fx.get_children():
		if str(c.name).begins_with("FloatingScoreLabel"):
			label_nodes += 1
	_check("label nodes <= MAX_LABELS", label_nodes <= max_labels)
	# Idle: pooled labels hide themselves (no lingering digits over board).
	# Time-based wait: FADE_SEC is wall-clock, frame counts are flaky.
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 5000:
		if _visible_label_texts(fx).is_empty():
			break
		await get_tree().process_frame
	_check("pooled labels hidden when idle", _visible_label_texts(fx).is_empty())

# --------------------------------------------------------- UI hierarchy ---

func _test_ui_hierarchy():
	var top_panel = game.get_node_or_null("HudLayer/HBoxContainer/TopBar/TopBarPanel")
	var bot_panel = game.get_node_or_null("HudLayer/HBoxContainer/BottomBar/BottomBarPanel")
	_check("TopBarPanel exists", top_panel != null)
	_check("BottomBarPanel exists", bot_panel != null)
	if top_panel != null:
		var tsb: StyleBox = top_panel.get_theme_stylebox("panel")
		var tf := tsb as StyleBoxFlat
		_check("TopBarPanel styled border", tf != null and tf.border_width_bottom > 0)
	if bot_panel != null:
		var bsb: StyleBox = bot_panel.get_theme_stylebox("panel")
		var bf2 := bsb as StyleBoxFlat
		_check("BottomBarPanel styled border", bf2 != null and bf2.border_width_top > 0)
	var progress = game.get_node_or_null("HudLayer/HBoxContainer/TopBar/HBoxContainer/MarginContainer/CurrentLevelProgress")
	if progress != null:
		var fill: StyleBox = progress.get_theme_stylebox("fill")
		var ff := fill as StyleBoxFlat
		_check("progress bar custom rounded fill", ff != null and ff.corner_radius_top_left > 0)
	else:
		_check("progress bar custom rounded fill", false)
	var feedback_script = load("res://scripts/button_feedback.gd")
	for btn_name in ["Shuffle", "Restart", "Back"]:
		var btn = game.get_node_or_null("HudLayer/HBoxContainer/BottomBar/MarginContainer/HBoxContainer/" + btn_name)
		var ok: bool = btn != null and feedback_script != null and btn.get_script() == feedback_script
		_check("button %s has press-feedback script" % btn_name, ok)

# ---------------------------------------------------- fingerprint helpers --

func _layer_kinds(fp: Dictionary) -> Array:
	var out: Array = []
	for l in fp["layers"]:
		out.append(l["kind"])
	return out

func _frame_colors(fp: Dictionary) -> Array:
	var f: Dictionary = fp["frame"]
	return [f.get("border_color"), f.get("bg_color")]

func _ambient_tuple(fp: Dictionary) -> Array:
	var a: Dictionary = fp["ambient"]
	return [a.get("amount"), a.get("lifetime"), a.get("gravity"), a.get("color")]

func _ui_tuple(fp: Dictionary) -> Array:
	var u: Dictionary = fp["ui"]
	return [u.get("top_bg"), u.get("top_accent"), u.get("bot_bg"), u.get("bot_accent"), u.get("fill")]

# ------------------------------------------------- same-index guard (W5) ---

func _parallax_instance_ids() -> Array:
	var out: Array = []
	var par = game.get_node_or_null("ParallaxBG")
	if par != null:
		for c in par.get_children():
			out.append(c.get_instance_id())
	return out

func _test_same_index_guard(applier) -> void:
	# MEDIUM regression: re-applying the SAME theme index must not rebuild
	# the parallax tree (node IDs stay stable); a real change must rebuild.
	applier.apply_theme(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var ids_a := _parallax_instance_ids()
	applier.apply_theme(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var ids_b := _parallax_instance_ids()
	_check("same-index apply_theme keeps node IDs stable",
		not ids_a.is_empty() and ids_a == ids_b)
	applier.apply_theme(2)
	await get_tree().process_frame
	await get_tree().process_frame
	var ids_c := _parallax_instance_ids()
	_check("different-index apply_theme rebuilds nodes", ids_b != ids_c)
	applier.apply_theme(0)
	await get_tree().process_frame

func _test_bat_shape(applier) -> void:
	# LOW regression: BatFlock must be real silhouettes (>=10-pt polygons),
	# not radius-3px circles that read as dots.
	applier.apply_theme(0)
	await get_tree().process_frame
	await get_tree().process_frame
	var decor = game.get_node_or_null("Decor")
	var bat = decor.get_node_or_null("Decor_BatFlock") if decor != null else null
	_check("theme 0 has Decor_BatFlock", bat != null)
	if bat == null:
		return
	var ok := true
	var polys := 0
	for c in bat.get_children():
		if c is Polygon2D:
			polys += 1
			if c.polygon.size() < 10:
				ok = false
	_check("bat silhouettes are real polygons (>=10 pts each)", ok and polys >= 3)

# ------------------------------------------------- label delivery (W5) -----

func _visible_label_texts(fx) -> Array:
	# Use the pool's authoritative _labels array: instantiated label roots
	# get auto-names (@Node2D@N) after the first, so name filtering is wrong.
	var out: Array = []
	for l in fx._labels:
		if l.visible:
			var lbl = l.get_node_or_null("ScoreLabel")
			if lbl != null:
				out.append(str(lbl.text))
	return out

func _test_label_delivery(fx) -> void:
	# MEDIUM regression: no silent score-label drops under pool pressure.
	# Start from a clean pool: intro-cascade labels may still be fading;
	# wait them out (time-based, deterministic).
	var tw := Time.get_ticks_msec()
	while Time.get_ticks_msec() - tw < 5000:
		if _visible_label_texts(fx).is_empty():
			break
		await get_tree().process_frame
	var max_labels: int = int(fx.get("MAX_LABELS"))
	# 1) Fill every slot in one frame: every request must be delivered.
	var texts: Array = []
	for i in range(max_labels):
		var t := "DELIVER%d" % i
		texts.append(t)
		fx.spawn_label(t, Vector2(40.0 + float(i) * 20.0, 100.0), 0)
	await get_tree().process_frame
	var visible_texts := _visible_label_texts(fx)
	var delivered := 0
	for t in texts:
		if t in visible_texts:
			delivered += 1
	_check("all %d rapid label requests delivered (%d)" % [max_labels, delivered],
		delivered == max_labels)
	# 2) Overflow while every slot is busy: the new requests must replace a
	# slot (explicit policy), never vanish silently.
	fx.spawn_label("OVERFLOW7", Vector2(100.0, 120.0), 0)
	fx.spawn_label("OVERFLOW8", Vector2(120.0, 120.0), 0)
	await get_tree().process_frame
	visible_texts = _visible_label_texts(fx)
	_check("overflow labels replace slots (no silent drop)",
		"OVERFLOW7" in visible_texts and "OVERFLOW8" in visible_texts)
	_check("overflow keeps pool bounded", visible_texts.size() <= max_labels)
	# 3) Idle: all hidden again (time-based).
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 5000:
		if _visible_label_texts(fx).is_empty():
			break
		await get_tree().process_frame
	_check("labels return to idle", _visible_label_texts(fx).is_empty())

# ------------------------------------------------- FX draw sources (W5) ----

func _test_fx_draw_sources(fx) -> void:
	# MEDIUM regression: GPUParticles2D renders via `texture`; an emitter
	# without one is invisible. Bursts AND the ambient FX need a source.
	var bursts_with_tex := 0
	var burst_total := 0
	for c in fx.get_children():
		if c is GPUParticles2D:
			burst_total += 1
			if c.texture != null:
				bursts_with_tex += 1
	_check("all burst emitters have a drawable texture (%d/%d)" % [bursts_with_tex, burst_total],
		burst_total > 0 and bursts_with_tex == burst_total)
	var amb = get_tree().get_first_node_in_group("ambient_fx")
	_check("ambient FX has a drawable texture",
		amb != null and (amb as GPUParticles2D).texture != null)

func _test_audio_pool_reset(fx) -> void:
	# MEDIUM regression: FxPool.reset() stops audio, hides labels, stops
	# bursts (no FX state leaks across games).
	_check("FxPool exposes reset()", fx.has_method("reset"))
	if not fx.has_method("reset"):
		return
	fx.spawn_burst(Vector2(100.0, 150.0), Color(1, 1, 1), 1.0)
	fx.spawn_label("RESETME", Vector2(100.0, 150.0), 0)
	await get_tree().process_frame
	fx.reset()
	await get_tree().process_frame
	var any_playing := false
	for c in fx.get_children():
		if c is AudioStreamPlayer and c.playing:
			any_playing = true
	_check("reset() stops all audio players", not any_playing)
	var any_visible := false
	for l in fx._labels:
		if l.visible:
			any_visible = true
	_check("reset() hides all labels", not any_visible)
	var any_emitting := false
	for c in fx.get_children():
		if c is GPUParticles2D and c.emitting:
			any_emitting = true
	_check("reset() stops bursts", not any_emitting)

func _test_label_prefab_clean() -> void:
	# LOW regression: the label prefab must not carry a dead
	# AudioStreamPlayer (audio is owned by FxPool).
	var prefab := load("res://scenes/floating_score_label.tscn")
	var inst = prefab.instantiate()
	var has_audio := false
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AudioStreamPlayer:
			has_audio = true
		for c in n.get_children():
			stack.push_back(c)
	_check("label prefab has no dead AudioStreamPlayer", not has_audio)
	inst.free()
