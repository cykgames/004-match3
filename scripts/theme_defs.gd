class_name ThemeDefs
extends RefCounted

## Static theme catalogue for the W5 polish pass. Each theme is a
## STRUCTURALLY distinct visual identity: different parallax layer
## compositions (names + factors + kinds), different decor node sets
## (names + kinds), different board frame geometry, different ambient FX
## and UI palette. All visuals are procedural (no external assets), so
## there is nothing new to license.

const THEME_INTERVAL := 3

static func theme_count() -> int:
	return 3

static func get_theme(index: int) -> Dictionary:
	var themes := [_spooky_night(), _candy_dawn(), _graveyard_mist()]
	return themes[posmod(index, themes.size())]

## Theme 0 — the original Halloween identity, kept as the level 1-3 look.
static func _spooky_night() -> Dictionary:
	return {
		"id": "spooky_night",
		"display_name": "Spooky Night",
		"layers": [
			{"name": "LayerFar_MoonlitSky", "kind": "gradient", "parallax": 0.15,
				"color_a": Color(0.05, 0.07, 0.16), "color_b": Color(0.13, 0.10, 0.24)},
			{"name": "LayerMid_BatHills", "kind": "silhouette", "parallax": 0.45,
				"color": Color(0.07, 0.09, 0.19), "hill_seed": 1.7, "hill_base": 250.0},
			{"name": "LayerNear_FogBand", "kind": "band", "parallax": 0.80,
				"color": Color(0.16, 0.13, 0.28, 0.55), "band_y": 300.0, "band_h": 60.0},
		],
		"decor": [
			{"name": "Decor_Moon", "kind": "disc", "color": Color(0.95, 0.90, 0.70),
				"pos": Vector2(172, 92), "radius": 17.0},
			{"name": "Decor_Web_TL", "kind": "web", "color": Color(0.80, 0.80, 0.90, 0.35),
				"pos": Vector2(0, 72), "radius": 46.0, "corner": 0},
			{"name": "Decor_Web_BR", "kind": "web", "color": Color(0.80, 0.80, 0.90, 0.30),
				"pos": Vector2(216, 312), "radius": 40.0, "corner": 2},
			{"name": "Decor_BatFlock", "kind": "bats", "color": Color(0.05, 0.05, 0.10),
				"pos": Vector2(40, 90)},
		],
		"frame": {"corner_radius": 2.0, "border_width": 3,
			"border_color": Color(0.55, 0.35, 0.75), "bg_color": Color(0.10, 0.07, 0.16, 0.35)},
		"ambient": {"name": "Ambient_EmberMotes", "amount": 10, "lifetime": 3.2,
			"gravity": Vector3(0, -14, 0), "color": Color(1.0, 0.62, 0.25, 0.8), "velocity": 12.0},
		"ui": {"topbar_bg": Color(0.11, 0.09, 0.20), "bottombar_bg": Color(0.11, 0.09, 0.20),
			"accent": Color(0.55, 0.35, 0.75), "progress_fill": Color(0.89, 0.49, 0.29)},
	}

## Theme 1 — bright candy morning: pastel sky gradient, cloud bank,
## lollipop + arch decor, falling sugar sparkles, rounded candy frame.
static func _candy_dawn() -> Dictionary:
	return {
		"id": "candy_dawn",
		"display_name": "Candy Dawn",
		"layers": [
			{"name": "LayerFar_CandySky", "kind": "gradient", "parallax": 0.10,
				"color_a": Color(0.98, 0.75, 0.85), "color_b": Color(0.65, 0.85, 0.98)},
			{"name": "LayerMid_CloudBank", "kind": "band", "parallax": 0.35,
				"color": Color(1.0, 1.0, 1.0, 0.50), "band_y": 190.0, "band_h": 55.0},
			{"name": "LayerNear_CandyHills", "kind": "band", "parallax": 0.70,
				"color": Color(0.95, 0.55, 0.70, 0.60), "band_y": 310.0, "band_h": 50.0},
		],
		"decor": [
			{"name": "Decor_Lollipop_L", "kind": "lollipop", "color": Color(0.95, 0.30, 0.45),
				"pos": Vector2(20, 272), "radius": 12.0},
			{"name": "Decor_Lollipop_R", "kind": "lollipop", "color": Color(0.45, 0.75, 0.95),
				"pos": Vector2(196, 268), "radius": 10.0},
			{"name": "Decor_CandyArch", "kind": "arch", "color": Color(1.0, 0.85, 0.40, 0.80),
				"pos": Vector2(108, 105), "radius": 30.0},
		],
		"frame": {"corner_radius": 8.0, "border_width": 2,
			"border_color": Color(0.95, 0.45, 0.60), "bg_color": Color(1.0, 0.95, 0.97, 0.25)},
		"ambient": {"name": "Ambient_SugarSparkle", "amount": 14, "lifetime": 2.2,
			"gravity": Vector3(0, 26, 0), "color": Color(1.0, 0.95, 0.60, 0.9), "velocity": 20.0},
		"ui": {"topbar_bg": Color(0.93, 0.72, 0.80), "bottombar_bg": Color(0.93, 0.72, 0.80),
			"accent": Color(0.95, 0.45, 0.60), "progress_fill": Color(0.45, 0.75, 0.95)},
	}

## Theme 2 — graveyard mist: teal gradient, tomb-row silhouette, ground
## mist band, tombstones + fence decor, rising fireflies, heavy stone frame.
static func _graveyard_mist() -> Dictionary:
	return {
		"id": "graveyard_mist",
		"display_name": "Graveyard Mist",
		"layers": [
			{"name": "LayerFar_MistTeal", "kind": "gradient", "parallax": 0.20,
				"color_a": Color(0.04, 0.10, 0.11), "color_b": Color(0.10, 0.20, 0.18)},
			{"name": "LayerMid_TombRow", "kind": "silhouette", "parallax": 0.55,
				"color": Color(0.05, 0.12, 0.12), "hill_seed": 8.9, "hill_base": 270.0},
			{"name": "LayerNear_GroundMist", "kind": "silhouette", "parallax": 0.85,
				"color": Color(0.55, 0.75, 0.65, 0.30), "hill_seed": 2.3, "hill_base": 330.0},
		],
		"decor": [
			{"name": "Decor_Tombstone_L", "kind": "tombstone", "color": Color(0.35, 0.42, 0.40),
				"pos": Vector2(24, 285), "radius": 11.0},
			{"name": "Decor_Tombstone_R", "kind": "tombstone", "color": Color(0.30, 0.37, 0.36),
				"pos": Vector2(188, 290), "radius": 9.0},
			{"name": "Decor_FenceRail", "kind": "fence", "color": Color(0.16, 0.20, 0.19),
				"pos": Vector2(108, 295)},
		],
		"frame": {"corner_radius": 0.0, "border_width": 5,
			"border_color": Color(0.40, 0.65, 0.55), "bg_color": Color(0.05, 0.10, 0.09, 0.40)},
		"ambient": {"name": "Ambient_Fireflies", "amount": 8, "lifetime": 4.0,
			"gravity": Vector3(0, -6, 0), "color": Color(0.65, 1.0, 0.55, 0.9), "velocity": 8.0},
		"ui": {"topbar_bg": Color(0.07, 0.13, 0.12), "bottombar_bg": Color(0.07, 0.13, 0.12),
			"accent": Color(0.40, 0.65, 0.55), "progress_fill": Color(0.65, 1.0, 0.55)},
	}
