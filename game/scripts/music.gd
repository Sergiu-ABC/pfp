extends Node
## Muzica: o piesă pentru pregătire și una pentru luptă, buclate, cu trecere lină între ele (CC0, vezi audio/music/).

const TRACKS := {"prep": "res://audio/music/relax_background1.ogg", "battle": "res://audio/music/fight_looped.wav"}
const BUS := "Music"
const FADE := 1.2          # secunde pentru trecerea între piese
const LEVEL_DB := -6.0     # nivelul de lucru al pieselor, sub efecte

var streams := {}
var players := {}          # nume → AudioStreamPlayer
var current := ""
var fades := {}            # nume → ținta în dB


func _ready() -> void:
	preload("res://scripts/sfx.gd").ensure_bus(BUS)
	for name in TRACKS:
		var stream := load(TRACKS[name]) as AudioStream   # resursa importată (în export nu există fișierul brut)
		if stream == null:
			continue
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		elif stream is AudioStreamWAV:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = stream_samples(stream)
		streams[name] = stream
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		p.stream = stream
		p.volume_db = -80.0
		add_child(p)
		players[name] = p


static func stream_samples(stream: AudioStreamWAV) -> int:
	var bytes := 2 if stream.format == AudioStreamWAV.FORMAT_16_BITS else 1
	return stream.data.size() / (bytes * (2 if stream.stereo else 1))




## Alege piesa; aceeași piesă nu repornește. "" oprește muzica (cu estompare).
func play(name: String) -> void:
	if name == current:
		return
	current = name
	for n in players:
		var p: AudioStreamPlayer = players[n]
		if n == name:
			fades[n] = LEVEL_DB
			if not p.playing:
				p.volume_db = -80.0
				p.play()
		else:
			fades[n] = -80.0


func _process(delta: float) -> void:
	for n in fades.keys():
		var p: AudioStreamPlayer = players[n]
		var target: float = fades[n]
		p.volume_db = move_toward(p.volume_db, target, delta * 74.0 / FADE)
		if is_equal_approx(p.volume_db, target):
			if target <= -79.0:
				p.stop()
			fades.erase(n)
