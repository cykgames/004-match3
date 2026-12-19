extends Node
## BGM + game-over SFX player for 004-match3 (audio-replacement pass,
## 2026-12-19). The game previously had no BGM at all (only a score blip in
## fx_pool.gd). This autoload adds one menu track plus one track per level
## theme (ThemeDefs: Spooky Night / Candy Dawn / Graveyard Mist, switching
## every THEME_INTERVAL levels), A/B crossfaded on Events.level_changed, and
## a one-shot game-over sting. Sources + licenses recorded in CREDITS.md.
##
## Headless contract (same as the other cykgames audio autoloads): streams
## are still loaded so tests can assert them, but nothing is played and no
## AudioStreamPlayers are created.

const THEME_INTERVAL := 3
const THEME_COUNT := 3

## Track key per theme index (matches ThemeDefs order).
const THEME_TRACKS: Array[String] = [
	"theme0_spooky_night",
	"theme1_candy_dawn",
	"theme2_graveyard_mist",
]

const FADE_SECONDS := 0.8
const FADE_FLOOR_DB := -36.0

var _streams: Dictionary = {}
var _players: Array = []
var _active := 0
var _current := ""
var _headless := false
var _game_over_player: AudioStreamPlayer


## Static so tests can map a level to its theme index without an instance.
## Mirrors ThemeApplier.theme_for_level (kept in sync with THEME_INTERVAL).
static func theme_for_level(level: int) -> int:
	return ((maxi(1, level) - 1) / THEME_INTERVAL) % THEME_COUNT


static func track_for_theme(index: int) -> String:
	return THEME_TRACKS[clampi(index, 0, THEME_TRACKS.size() - 1)]


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	for key in ["menu"] + THEME_TRACKS:
		var path := "res://assets/audio/bgm/%s.ogg" % key
		if ResourceLoader.exists(path):
			var s: AudioStream = load(path)
			if s != null:
				# Loop forward so a 45 s trim plays seamlessly under a level
				# that can last minutes. loop_mode 1 = LOOP_MODE_FORWARD.
				if "loop_mode" in s:
					s.loop_mode = 1
				elif "loop" in s:
					s.loop = true
				_streams[key] = s
	if _headless:
		return
	for i in 2:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	# One-shot game-over sting (separate from the A/B BGM pair).
	if ResourceLoader.exists("res://assets/audio/game_over.ogg"):
		_game_over_player = AudioStreamPlayer.new()
		add_child(_game_over_player)
		_game_over_player.stream = load("res://assets/audio/game_over.ogg")
	if Events.has_signal("level_changed"):
		Events.level_changed.connect(_on_level_changed)
	play_menu()


func _on_level_changed(level: int) -> void:
	play_for_theme(theme_for_level(level))


func play_menu() -> void:
	_play_key("menu")


func play_for_theme(index: int) -> void:
	_play_key(track_for_theme(index))


func play_game_over() -> void:
	if _headless or _game_over_player == null:
		return
	_game_over_player.play()


func stop_all() -> void:
	_current = ""
	for p in _players:
		var ap: AudioStreamPlayer = p
		ap.stop()
	if _game_over_player != null:
		_game_over_player.stop()


func _play_key(key: String) -> void:
	if _headless or key == _current or not _streams.has(key) or _players.is_empty():
		return
	_current = key
	var incoming: AudioStreamPlayer = _players[_active]
	var outgoing: AudioStreamPlayer = _players[1 - _active]
	_active = 1 - _active
	var was_playing := outgoing.playing
	if was_playing:
		var tw := create_tween()
		tw.tween_property(outgoing, "volume_db", FADE_FLOOR_DB, FADE_SECONDS)
		tw.tween_callback(outgoing.stop)
	incoming.stream = _streams[key]
	incoming.volume_db = FADE_FLOOR_DB if was_playing else 0.0
	incoming.play()
	if was_playing:
		var tw2 := create_tween()
		tw2.tween_property(incoming, "volume_db", 0.0, FADE_SECONDS)