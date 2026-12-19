extends Node
## Plays sound effects. Autoloaded as `Sfx`, so any script can do: Sfx.play(&"pop")
##
## With hundreds of enemies dying, the same sound could fire 50 times in one frame,
## which turns into noise. So each sound has a few "voices" and a minimum gap between plays.
## Press M to mute / unmute.

## Sounds that exist in assets/audio/sfx/ (made by tools/generate_sfx.gd).
const SOUNDS: Array[StringName] = [
	&"shoot", &"hit", &"pop", &"gem", &"level_up", &"click", &"hurt", &"slam", &"cannon",
	&"stomp_warn", &"stomp", &"alert", &"boss_roar", &"victory", &"defeat",
	&"burp", &"fart", &"fart_long", &"fart_epic",
]
## How many copies of one sound can overlap.
const VOICES_PER_SOUND := 5
## Minimum milliseconds between two plays of the same sound (rapid-fire sounds only).
const MIN_GAP_MS := {&"shoot": 45, &"hit": 30, &"pop": 35, &"gem": 25, &"fart": 70}
## Overall loudness in decibels (0 = full, -6 = about half).
const MASTER_DB := -6.0

var muted: bool = false

var _voices: Dictionary = {}     # sound -> Array[AudioStreamPlayer]
var _next_voice: Dictionary = {} # sound -> which voice to use next
var _last_play_ms: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menu sounds must work while the game is paused
	for sound in SOUNDS:
		var path := "res://assets/audio/sfx/%s.wav" % sound
		if not ResourceLoader.exists(path):
			push_warning("Sfx: missing %s (run tools/generate_sfx.gd)" % path)
			continue
		var stream: AudioStream = load(path)
		var voices: Array[AudioStreamPlayer] = []
		for n in VOICES_PER_SOUND:
			var player := AudioStreamPlayer.new()
			player.stream = stream
			add_child(player)
			voices.append(player)
		_voices[sound] = voices
		_next_voice[sound] = 0


## Plays a sound. `pitch` 1.0 = normal; a little random pitch keeps repeats from sounding robotic.
func play(sound: StringName, pitch: float = 1.0, volume_db: float = 0.0, pitch_jitter: float = 0.06) -> void:
	if muted or not _voices.has(sound):
		return
	var now := Time.get_ticks_msec()
	var gap: int = MIN_GAP_MS.get(sound, 0)
	if gap > 0 and now - int(_last_play_ms.get(sound, -100000)) < gap:
		return
	_last_play_ms[sound] = now

	var voices: Array = _voices[sound]
	var player: AudioStreamPlayer = voices[_next_voice[sound]]
	_next_voice[sound] = (_next_voice[sound] + 1) % voices.size()
	player.pitch_scale = maxf(pitch * (1.0 + randf_range(-pitch_jitter, pitch_jitter)), 0.05)
	player.volume_db = MASTER_DB + volume_db
	player.play()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_M:
		muted = not muted
		if muted:
			for voices: Array in _voices.values():
				for player: AudioStreamPlayer in voices:
					player.stop()
