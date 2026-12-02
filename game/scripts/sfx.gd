extends Node
## Sunete scurte generate la pornire din sinus, pătrat, triunghi și zgomot, cu anvelope simple.
## Nu folosesc fișiere audio, deci nu există drepturi de verificat.

const RATE := 22050
## Eveniment → fișier din game/audio/ (Kenney Interface Sounds, CC0; vezi LICENSE-kenney-interface-sounds.txt).
const FILES := {"ui": "click_001", "buy": "confirmation_001", "place": "drop_001", "pick": "select_001",
	"level": "maximize_001", "evolve": "confirmation_003", "error": "error_001", "start": "switch_001",
	"win": "confirmation_004", "lose": "error_005",
	# Kenney Impact Sounds și RPG Audio (CC0): vânzare, reroll, cronometru, lovituri, eliminare.
	"sell": "handleCoins2", "reroll": "bookFlip2", "tick": "metalClick",
	"hit": "impactPunch_medium_000", "super": "impactPunch_heavy_000", "weak": "impactSoft_medium_000",
	"death": "impactSoft_heavy_000",
	# lovitura după tipul de abilitate al atacatorului (cheile din rules.json)
	"hit_mugur": "impactWood_medium_000", "hit_venin": "impactTin_medium_000", "hit_jar": "impactMetal_medium_000",
	"hit_val": "impactGlass_light_000", "hit_fulger": "impactPlate_medium_000", "hit_lut": "impactSoft_heavy_001",
	"hit_vant": "impactGeneric_light_000"}
const SFX_BUS := "SFX"

var bank := {}
var players: Array[AudioStreamPlayer] = []
var cursor := 0
var last_played := {}
var history: Array = []       # numele sunetelor redate (pentru proba automată)


## Magistrala „SFX” (și „Music”) se creează în cod; volumul fiecăreia e liniar, 0–1, peste volumul general (Master).
static func ensure_bus(bus_name: String) -> int:
	var i := AudioServer.get_bus_index(bus_name)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(i, bus_name)
		AudioServer.set_bus_send(i, "Master")
	return i


static func set_bus_linear(bus_name: String, linear: float) -> void:
	var i := ensure_bus(bus_name)
	AudioServer.set_bus_mute(i, linear <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.001)))


func _ready() -> void:
	ensure_bus(SFX_BUS)
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = SFX_BUS
		add_child(p)
		players.append(p)
	bank.ui = _synth([{"f0": 1150, "dur": 0.04, "amp": 0.18}])
	bank.error = _synth([{"f0": 190, "f1": 150, "dur": 0.16, "wave": "square", "amp": 0.12, "decay": 1.0}])
	bank.buy = _synth([{"f0": 660, "dur": 0.07, "amp": 0.2}, {"f0": 990, "at": 0.06, "dur": 0.12, "amp": 0.2}])
	bank.place = _synth([{"f0": 0, "dur": 0.07, "wave": "noise", "lp": 0.08, "amp": 0.5},
		{"f0": 180, "f1": 110, "dur": 0.09, "amp": 0.3}])
	bank.pick = _synth([{"f0": 520, "f1": 780, "dur": 0.06, "wave": "tri", "amp": 0.2}])
	bank.hit = _synth([{"f0": 0, "dur": 0.06, "wave": "noise", "lp": 0.35, "amp": 0.35},
		{"f0": 150, "f1": 90, "dur": 0.08, "amp": 0.3}])
	bank.super = _synth([{"f0": 0, "dur": 0.09, "wave": "noise", "lp": 0.6, "amp": 0.4},
		{"f0": 1400, "f1": 900, "dur": 0.12, "wave": "tri", "amp": 0.18}, {"f0": 110, "dur": 0.12, "amp": 0.35}])
	bank.weak = _synth([{"f0": 0, "dur": 0.05, "wave": "noise", "lp": 0.1, "amp": 0.25}])
	bank.cast = _synth([{"f0": 320, "f1": 980, "dur": 0.22, "wave": "tri", "amp": 0.2, "decay": 1.2},
		{"f0": 1960, "at": 0.12, "dur": 0.12, "amp": 0.08}])
	bank.shield = _synth([{"f0": 880, "dur": 0.3, "amp": 0.12, "trem": 28.0},
		{"f0": 1320, "dur": 0.3, "amp": 0.1, "trem": 28.0}])
	bank.heal = _synth([{"f0": 523, "dur": 0.12, "amp": 0.15}, {"f0": 659, "at": 0.07, "dur": 0.12, "amp": 0.15},
		{"f0": 784, "at": 0.14, "dur": 0.2, "amp": 0.15}])
	bank.item = _synth([{"f0": 1047, "dur": 0.1, "wave": "tri", "amp": 0.15}, {"f0": 1568, "at": 0.08, "dur": 0.22, "wave": "tri", "amp": 0.15}])
	bank.death = _synth([{"f0": 420, "f1": 70, "dur": 0.45, "wave": "square", "amp": 0.08, "decay": 1.0},
		{"f0": 0, "dur": 0.25, "wave": "noise", "lp": 0.05, "amp": 0.4}])
	bank.evolve = _synth([{"f0": 523, "dur": 0.16, "amp": 0.16}, {"f0": 659, "at": 0.12, "dur": 0.16, "amp": 0.16},
		{"f0": 784, "at": 0.24, "dur": 0.16, "amp": 0.16}, {"f0": 1047, "at": 0.36, "dur": 0.55, "amp": 0.18, "decay": 1.5},
		{"f0": 2093, "at": 0.36, "dur": 0.5, "wave": "tri", "amp": 0.05, "trem": 18.0}])
	bank.level = _synth([{"f0": 392, "dur": 0.1, "wave": "tri", "amp": 0.18}, {"f0": 587, "at": 0.08, "dur": 0.1, "wave": "tri", "amp": 0.18},
		{"f0": 784, "at": 0.16, "dur": 0.25, "wave": "tri", "amp": 0.18}])
	bank.coin = _synth([{"f0": 1319, "dur": 0.08, "wave": "tri", "amp": 0.18}, {"f0": 1760, "at": 0.07, "dur": 0.18, "wave": "tri", "amp": 0.18}])
	bank.start = _synth([{"f0": 392, "dur": 0.14, "wave": "square", "amp": 0.08}, {"f0": 523, "at": 0.12, "dur": 0.3, "wave": "square", "amp": 0.08}])
	bank.win = _synth([{"f0": 523, "dur": 0.15, "wave": "tri", "amp": 0.2}, {"f0": 659, "at": 0.12, "dur": 0.15, "wave": "tri", "amp": 0.2},
		{"f0": 784, "at": 0.24, "dur": 0.5, "wave": "tri", "amp": 0.2, "decay": 1.2}, {"f0": 1047, "at": 0.24, "dur": 0.5, "amp": 0.1}])
	bank.lose = _synth([{"f0": 392, "dur": 0.2, "wave": "tri", "amp": 0.2}, {"f0": 330, "at": 0.18, "dur": 0.2, "wave": "tri", "amp": 0.2},
		{"f0": 262, "at": 0.36, "dur": 0.5, "wave": "tri", "amp": 0.2, "decay": 1.2}])


	# Fișierele CC0 (Kenney Interface Sounds, game/audio/) înlocuiesc sintezele; sintezele rămân rezervă.
	for name in FILES:
		var path: String = "res://audio/%s.ogg" % FILES[name]
		var stream := load(path) as AudioStream   # resursa importată: în export fișierul .ogg brut nu există
		if stream != null:
			bank[name] = stream


## Redă un sunet; același sunet nu se repetă mai des de 45 ms (o lovitură în grup nu devine zgomot).
func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not bank.has(name):
		return
	var now := Time.get_ticks_msec()
	if now - int(last_played.get(name, -1000)) < 45:
		return
	last_played[name] = now
	history.append(name)
	var p := players[cursor]
	cursor = (cursor + 1) % players.size()
	p.stream = bank[name]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func _synth(parts: Array) -> AudioStreamWAV:
	var length := 0.0
	for part in parts:
		length = maxf(length, float(part.get("at", 0.0)) + float(part.dur))
	var n := int(length * RATE) + 1
	var buf := PackedFloat32Array()
	buf.resize(n)
	var noise_seed := 22222
	for part in parts:
		var phase := 0.0
		var y := 0.0
		var start := int(float(part.get("at", 0.0)) * RATE)
		var count := int(float(part.dur) * RATE)
		var f0 := float(part.f0)
		var f1 := float(part.get("f1", part.f0))
		var wave: String = part.get("wave", "sine")
		var amp := float(part.get("amp", 0.2))
		var decay := float(part.get("decay", 2.0))
		var trem := float(part.get("trem", 0.0))
		for i in count:
			var k := float(i) / count
			phase += lerpf(f0, f1, k) / RATE
			var s := 0.0
			match wave:
				"sine":
					s = sin(TAU * phase)
				"square":
					s = 1.0 if fmod(phase, 1.0) < 0.5 else -1.0
				"tri":
					s = 4.0 * absf(fmod(phase, 1.0) - 0.5) - 1.0
				"noise":
					noise_seed = (noise_seed * 1103515245 + 12345) & 0x7fffffff
					s = float(noise_seed) / float(0x3fffffff) - 1.0
			if part.has("lp"):
				y += float(part.lp) * (s - y)
				s = y
			var env := minf(1.0, float(i) / (0.004 * RATE)) * pow(1.0 - k, decay)
			if trem > 0:
				env *= 0.65 + 0.35 * sin(TAU * trem * i / RATE)
			buf[start + i] += s * env * amp
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	return stream
