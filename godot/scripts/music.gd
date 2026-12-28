extends Node
static var prof_on := false
static var prof_us := 0
## Item 2a — rádio nos carros e música dinâmica. Tudo sintetizado no próprio jogo (sem arquivos):
## - `render(spec)` monta uma faixa em loop (bateria, baixo, acordes, melodia) por estilo e semente;
##   roda numa thread de fundo (WorkerThreadPool), uma faixa de cada vez, depois do carregamento.
## - Rádio: estações com 2 faixas cada; entre as faixas às vezes entra a vinheta + o locutor
##   ("embromation" com formantes) e uma legenda engraçada na tela. Botão RÁDIO no carro troca de estação.
## - Música dinâmica (a pé ou com o rádio desligado): tensão em perseguição (≥2★ com a polícia sabendo),
##   calma na praia; no resto, só os sons da cidade. Troca com fade de ~2,5 s.

const SR := 22050.0
const NTRACK := 4          # músicas por estação

const STATIONS := [
	{"name": "RÁDIO BAILE 103.3", "style": "funk", "bpm": 130.0},
	{"name": "POP MAUÁ FM 98.7", "style": "pop", "bpm": 122.0},
	{"name": "ROCK PESADO 91.1", "style": "rock", "bpm": 146.0},
	{"name": "LO-FI DA MADRUGADA 88.5", "style": "lofi", "bpm": 78.0},
	{"name": "FORRÓ & BREGA 105.9", "style": "forro", "bpm": 112.0},
]

const DJ_LINES := {
	"funk": ["É o baile da quebrada, segura que o grave tá batendo!", "Alô motorista, abaixa o vidro e deixa o bairro ouvir!", "Mandou mensagem pedindo música? Aqui não tem pedido, só pancadão!"],
	"pop": ["Pop Mauá FM: a rádio que toca a mesma música três vezes por hora!", "Trânsito na avenida? Aproveita e canta junto!", "Sorteio do dia: um pneu reserva. Liga já!"],
	"rock": ["ROCK PESADO! Se o carro tremer, é o volume, não o motor!", "Recado pro motorista da frente: anda, meu chapa!", "Próxima música dedicada a quem bateu o carro hoje. Força!"],
	"lofi": ["Madrugada tranquila... a não ser pela sirene ali atrás.", "Respira fundo. Dirige devagar. Ou não, você que sabe.", "Lo-fi pra estudar, relaxar ou fugir da polícia com calma."],
	"forro": ["Arrasta o pé, motorista! Mas não no freio!", "Forró e brega pra quem tá com saudade do ex... e do carro roubado.", "Saudade é igual a multa: chega quando a gente menos espera!"],
}

var main: Node3D
var tracks := {}          # "funk_0" → AudioStreamWAV
var djs := {}             # "funk" → [vinheta, locutor]
var _queue: Array = []
var _busy := false
var station := -1         # -1 = desligado
var last_station := 0
var _chase_on := false
var enabled := true        # música dinâmica
var radio_vol := 0.8
var _pa: AudioStreamPlayer      # tocando
var _pb: AudioStreamPlayer      # entrando (crossfade)
var _cur_key := ""
var _fade := 0.0
var _plays := 0.0          # tempo tocando a faixa atual
var _track_i := 0
var _dj_t := -1.0
var _mood := ""
var _mood_t := 0.0
var _in_car := false
var _msg := ""
var _instant := false

func setup(m: Node3D) -> void:
	main = m
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_pa = _player()
	_pb = _player()
	# ordem de geração: 1ª faixa e locutor de cada estação primeiro (o locutor era o último da fila
	# e no celular demorava minutos = "não falava"), depois a tensão e as 2ªs faixas
	for i in STATIONS.size():
		var st0: Dictionary = STATIONS[i]
		_queue.append({"key": "%s_0" % st0.style, "style": st0.style, "bpm": st0.bpm, "seed": 100 + i * 17})
	_queue.append({"key": "chase_0", "style": "chase", "bpm": 150.0, "seed": 11})
	_queue.append({"key": "gang_0", "style": "chase", "bpm": 96.0, "seed": 666})     # Lote 45: perseguição da gangue
	_queue.append({"key": "club_0", "style": "funk", "bpm": 128.0, "seed": 777})
	# Lote 47: 4 músicas por estação (antes 2 quase iguais: mesmo arranjo, só mudava o tom)
	for k in range(1, NTRACK):
		for i in STATIONS.size():
			var st1: Dictionary = STATIONS[i]
			_queue.append({"key": "%s_%d" % [st1.style, k], "style": st1.style, "bpm": st1.bpm * [1.0, 1.05, 0.94, 1.09][k], "seed": 100 + i * 17 + k * 5, "v": k})
	_make_panel()
	if OS.get_environment("MUSIC_SYNC") != "":
		# testes: gera na hora
		while not _queue.is_empty():
			var j: Dictionary = _queue.pop_front()
			_done(j, _render_job(j))

func _player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.volume_db = -60.0
	add_child(p)
	return p

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	if main == null:
		return
	_panel_tick(dt)
	if not _busy and not _queue.is_empty():
		_busy = true
		var job: Dictionary = _queue.pop_front()
		WorkerThreadPool.add_task(func():
			var w = _render_job(job)
			call_deferred("_done", job, w), false, "musica")
	var pl = main.player
	var car = pl.vehicle
	var in_car: bool = car != null and not main.combat.dead and main.interior == ""
	if in_car != _in_car:
		_in_car = in_car
		if in_car:
			# viatura/ambulância: rádio desligado; carro comum lembra a última estação
			# Lote 45: avião, helicóptero e barco também têm rádio (só viatura e bicicleta não)
			station = -1 if (car.get("police") == true or car.get("variant") == "bike") else last_station
			_instant = true
			if station >= 0:
				_announce()
		else:
			station = -1
			_instant = true
	var want := ""
	# (Lote 60) perseguição (polícia/gangue) tem prioridade sobre o rádio do carro: a música de
	# tensão corta o rádio na hora; acabou a perseguição, a estação volta (a escolha fica guardada)
	var mood: String = _mood_tick(dt) if enabled and not main.combat.dead else ""
	var chase_on := mood != ""
	if chase_on != _chase_on:
		_chase_on = chase_on
		if in_car:
			_instant = true
	if in_car and chase_on:
		want = mood
	elif in_car and station >= 0:
		var stv: Dictionary = STATIONS[station]
		var key := "%s_%d" % [stv.style, _track_i]
		if not tracks.has(key):
			key = "%s_0" % stv.style
		want = key if tracks.has(key) else ""
		_plays += dt
		# troca de faixa a cada ~2 voltas; às vezes entra o locutor antes
		if want != "" and _cur_key == want and _plays > _len(want) * 2.0 - 0.5:
			_plays = 0.0
			# próxima música sorteada (nunca a mesma), entre as que já ficaram prontas
			var ok: Array = []
			for k2 in NTRACK:
				if k2 != _track_i and tracks.has("%s_%d" % [stv.style, k2]):
					ok.append(k2)
			_track_i = ok[randi() % ok.size()] if not ok.is_empty() else 0
			if randf() < 0.7 and (djs.has(stv.style) or _tts()):
				_dj(stv.style)
	elif enabled and main.club_sys and main.club_sys.inside and tracks.has("club_0"):
		want = "club_0"          # dentro da boate
	elif enabled and not main.combat.dead:
		# a pé só toca a tensão (polícia ou gangue atrás de você); sem perseguição não há música a pé
		want = mood
	_mix(want, dt)

func _len(key: String) -> float:
	var w: AudioStreamWAV = tracks[key]
	return w.data.size() / 2.0 / SR

## música dinâmica: perseguição > praia > nada
func _mood_tick(dt: float) -> String:
	_mood_t -= dt
	if _mood_t <= 0.0:
		_mood_t = 1.0
		var m := ""
		if main.wanted >= 2 and main.police.knows:
			m = "chase_0"
		elif main.gangs and main.gangs.hunter != "" and main.gangs.skulls >= 1:
			m = "gang_0"
		_mood = m if tracks.has(m) else ""
	return _mood

func _mix(want: String, dt: float) -> void:
	var vol_target: float = radio_vol if _in_car else 0.55
	if _in_car:
		vol_target *= 0.75          # o motor também toca
	if want != _cur_key and _instant:
		# troca de estação / entrar no carro: corte na hora (sem fade)
		_pb.stop()
		_pa.stop()
		_cur_key = want
		_plays = 0.0
		_fade = 1.0
		if want != "":
			_pa.stream = tracks[want]
			_pa.play()
	_instant = false
	if want != _cur_key:
		# troca: o que toca vai para B e some; a nova entra em A
		var tmp := _pb
		_pb = _pa
		_pa = tmp
		_cur_key = want
		_fade = 0.0
		_plays = 0.0
		if want != "":
			var w: AudioStreamWAV = tracks[want]
			_pa.stream = w
			_pa.volume_db = -60.0
			_pa.play()
		else:
			_pa.stop()
	_fade = minf(1.0, _fade + dt / 2.5)
	if _cur_key != "":
		var duck := 0.2 if _dj_t > 0.0 else 1.0
		_pa.volume_db = linear_to_db(maxf(0.0005, vol_target * _fade * duck))
	var out := 1.0 - _fade
	if _pb.playing:
		_pb.volume_db = linear_to_db(maxf(0.0005, vol_target * out))
		if out <= 0.001:
			_pb.stop()
	if _dj_t > 0.0:
		_dj_t -= dt

## vinheta + locutor por cima da música (abaixa a música); a frase aparece pequena no painel do rádio
var _djp: AudioStreamPlayer
func _dj(_style: String) -> void:
	# locutor removido a pedido do usuário (sem voz e sem gerar os clipes em segundo plano);
	# a troca de estação continua mostrando só o logo ao lado do minimapa
	return

## logo da estação ao lado do minimapa por alguns segundos
func _announce() -> void:
	_panel_t = 4.0
	if station >= 0 and (djs.has(STATIONS[station].style) or _tts()):
		_dj(STATIONS[station].style)

func _tts() -> bool:
	return main != null and main.get("voices") != null and main.voices.tts_on() and main.voices.tts_voice != ""

## botão do HUD: próxima estação → ... → desligado → primeira
func next_station() -> void:
	if not _in_car:
		return
	station += 1
	if station >= STATIONS.size():
		station = -1
	if station >= 0:
		last_station = station
	_track_i = randi() % NTRACK      # cada troca de estação cai numa música diferente (sem pronta = a 1ª)
	_plays = 0.0
	_instant = true
	if _djp:
		_djp.stop()
	if _dj_t > 0.0 and _tts():
		DisplayServer.tts_stop()
	_dj_t = 0.0
	_sub_t = 0.0
	_announce()

func _done(job: Dictionary, w) -> void:
	_busy = false
	if w == null:
		return
	if job.style == "dj":
		djs[job.st] = w
	else:
		tracks[job.key] = w

# ================================================================ síntese (roda em thread)
func _render_job(job: Dictionary):
	if job.style == "dj":
		return [null, _dj_voice(job.seed, int(job.get("si", 0)))]
	return _wav(render(job))

static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(SR)
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = samples.size()
	return w

static func _hz(note: float) -> float:
	return 440.0 * pow(2.0, (note - 69.0) / 12.0)

## faixa completa: 8 compassos (A A B A com variações) em loop
static func render(spec: Dictionary) -> PackedFloat32Array:
	var style: String = spec.style
	var bpm: float = spec.bpm
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec.seed)
	var step := 60.0 / bpm / 4.0             # 1/16
	var bars := 8
	var n := int(bars * 16 * step * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	var root := 48 + rng.randi_range(0, 7)    # tom
	var minor := style in ["chase", "funk", "rock", "lofi"]
	var scale := [0, 2, 3, 5, 7, 8, 10] if minor else [0, 2, 4, 5, 7, 9, 11]
	# progressões (graus da escala)
	var progs := {"pop": [0, 4, 5, 3], "funk": [0, 0, 5, 6], "rock": [0, 5, 3, 4], "lofi": [1, 4, 0, 5], "forro": [0, 3, 4, 0], "chase": [0, 0, 5, 4], "beach": [0, 3, 4, 3]}
	var prog: Array = progs.get(style, [0, 3, 4, 0])
	# variações (Lote 47): cada música da estação com outra progressão
	var alt := {"pop": [[5, 3, 0, 4], [0, 5, 3, 4], [3, 4, 5, 5]], "funk": [[0, 3, 0, 5], [5, 5, 3, 4], [0, 6, 5, 4]],
		"rock": [[0, 3, 4, 3], [5, 3, 0, 4], [0, 6, 5, 6]], "lofi": [[3, 2, 1, 0], [5, 3, 1, 4], [1, 5, 3, 4]],
		"forro": [[0, 4, 3, 4], [5, 3, 4, 0], [0, 0, 3, 4]]}
	var vv: int = int(spec.get("v", 0))
	if vv > 0 and alt.has(style):
		prog = alt[style][(vv - 1) % 3]
	var swing := 0.12 if style in ["lofi", "beach"] else 0.0
	for bar in bars:
		var deg: int = prog[bar % 4]
		var chord_root: int = root + scale[deg % 7]
		var third: int = root + scale[(deg + 2) % 7] + (12 if (deg + 2) >= 7 else 0)
		var fifth: int = root + scale[(deg + 4) % 7] + (12 if (deg + 4) >= 7 else 0)
		var seventh: int = root + scale[(deg + 6) % 7] + (12 if (deg + 6) >= 7 else 0)
		var b_sec := bar >= 4 and bar < 6       # parte B
		for s in 16:
			var t0 := (bar * 16 + s) * step + (swing * step if s % 2 == 1 else 0.0)
			match style:
				"funk":
					if s in [0, 3, 6, 10] or (b_sec and s == 13):
						_kick(out, t0, 0.9, 55.0)
						_bass808(out, t0, step * 3.0, _hz(chord_root - 12), 0.55)
					if s in [4, 12]:
						_snare(out, t0, 0.55, rng)
					if s in [7, 14] and rng.randf() < 0.7:
						_tom(out, t0, 0.35, 180.0 + s * 4.0)
					if s % 2 == 0:
						_hat(out, t0, 0.12 + (0.06 if s % 4 == 2 else 0.0), false, rng)
					if s in [2, 10] and b_sec:
						_pluck(out, t0, step * 2.0, _hz(fifth + 12), 0.18, 1)
				"pop":
					if s % 4 == 0:
						_kick(out, t0, 0.85, 50.0)
					if s in [4, 12]:
						_clap(out, t0, 0.5, rng)
					if s % 4 == 2:
						_hat(out, t0, 0.22, true, rng)
					elif s % 2 == 1:
						_hat(out, t0, 0.08, false, rng)
					if s % 2 == 0:
						_bass(out, t0, step * 1.8, _hz(chord_root - 12 + (12 if s % 8 == 6 else 0)), 0.32, 2)
					if s == 0:
						_pad(out, t0, step * 16.0, [_hz(chord_root), _hz(third), _hz(fifth)], 0.13)
					if not b_sec and s % 3 == 0:
						var arp: Array = [chord_root, third, fifth, third + 12]
						_pluck(out, t0, step * 2.0, _hz(arp[(s / 3) % 4] + 12), 0.14, 2)
					if b_sec and s in [0, 6, 10, 12]:
						_pluck(out, t0, step * 3.0, _hz(root + 12 + scale[rng.randi_range(0, 4)]), 0.2, 1)
				"rock":
					if s in [0, 8, 10] or (b_sec and s == 3):
						_kick(out, t0, 0.95, 60.0)
					if s in [4, 12]:
						_snare(out, t0, 0.65, rng)
					if s % 2 == 0:
						_hat(out, t0, 0.13, false, rng)
					if s % 2 == 0:
						_power(out, t0, step * (1.8 if s % 4 else 2.0), _hz(chord_root - 12), 0.22)
						_bass(out, t0, step * 1.7, _hz(chord_root - 24), 0.3, 1)
					if b_sec and s in [0, 4, 7, 10, 12]:
						_lead(out, t0, step * 2.5, _hz(root + 24 + scale[rng.randi_range(0, 6)]), 0.12)
				"lofi":
					if s in [0, 7, 10]:
						_kick(out, t0, 0.6, 52.0)
					if s in [4, 12]:
						_snare(out, t0, 0.32, rng)
					if s % 2 == 0:
						_hat(out, t0, 0.06, false, rng)
					if s == 0 or s == 9:
						_rhodes(out, t0, step * (9.0 if s == 0 else 7.0), [_hz(chord_root), _hz(third), _hz(fifth), _hz(seventh)], 0.11)
					if s in [0, 6, 11]:
						_bass(out, t0, step * 4.0, _hz(chord_root - 12), 0.28, 0)
					if rng.randf() < 0.12:
						_pluck(out, t0, step * 3.0, _hz(root + 24 + scale[rng.randi_range(0, 6)]), 0.08, 0)
				"forro":
					# zabumba (grave no 1 e no "e" do 2), triângulo em 16ts, sanfona nos acordes
					if s in [0, 6, 8, 14]:
						_kick(out, t0, 0.75, 70.0)
					if s in [4, 12]:
						_tom(out, t0, 0.3, 140.0)
					_hat(out, t0, 0.07 + (0.08 if s % 4 == 2 else 0.0), true, rng)
					if s in [0, 6, 8, 12]:
						_bass(out, t0, step * 2.0, _hz((chord_root if s != 6 else fifth) - 12), 0.3, 0)
					if s % 4 == 2:
						_accordion(out, t0, step * 1.6, [_hz(chord_root + 12), _hz(third + 12), _hz(fifth + 12)], 0.1)
					if b_sec and s % 2 == 0:
						_accordion(out, t0, step * 1.8, [_hz(root + 24 + scale[(s / 2 + bar) % 7])], 0.09)
				"chase":
					if s % 4 == 0 or (s == 10):
						_kick(out, t0, 0.9, 58.0)
					if s in [4, 12]:
						_snare(out, t0, 0.55, rng)
					_hat(out, t0, 0.06 + (0.06 if s % 2 == 0 else 0.0), false, rng)
					_bass(out, t0, step * 0.9, _hz(chord_root - 12 + (7 if s % 8 == 6 else 0)), 0.3, 1)
					if s in [0, 3, 6]:
						_stab(out, t0, step * 1.2, [_hz(chord_root + 12), _hz(third + 12), _hz(fifth + 12)], 0.12)
					if b_sec and s in [0, 8]:
						_tom(out, t0, 0.5, 110.0)
				"beach":
					if s in [0, 10]:
						_kick(out, t0, 0.45, 55.0)
					if s in [4, 12]:
						_snare(out, t0, 0.18, rng)
					_hat(out, t0, 0.05, true, rng)      # chocalho
					if s in [0, 3, 8, 11]:
						_bass(out, t0, step * 2.5, _hz(chord_root - 12 + (7 if s in [3, 11] else 0)), 0.25, 0)
					if s % 2 == 0 and rng.randf() < 0.7:
						var pen := [0, 2, 4, 7, 9]
						_marimba(out, t0, step * 3.0, _hz(root + 12 + pen[rng.randi_range(0, 4)] + (12 if rng.randf() < 0.3 else 0)), 0.16)
					if s == 0:
						_pad(out, t0, step * 16.0, [_hz(chord_root), _hz(third), _hz(fifth)], 0.06)
	if style == "lofi":
		# chiado de vinil
		for i in n:
			if rng.randf() < 0.0006:
				out[i] += rng.randf_range(-0.25, 0.25)
	# compressão suave + normaliza
	var mx := 0.001
	for i in n:
		out[i] = tanh(out[i] * 1.4)
		mx = maxf(mx, absf(out[i]))
	var g := 0.85 / mx
	for i in n:
		out[i] *= g
	# emenda do loop: fade de 20 ms nas pontas
	var f := int(0.02 * SR)
	for i in f:
		out[i] *= float(i) / f
		out[n - 1 - i] *= float(i) / f
	return out

static func _add(out: PackedFloat32Array, t0: float, dur: float, fn: Callable) -> void:
	var i0 := int(t0 * SR)
	var cnt := int(dur * SR)
	var n := out.size()
	for k in cnt:
		var idx := (i0 + k) % n          # o que passa do fim entra no começo (loop sem corte)
		out[idx] += fn.call(k / SR)

# ---------------------------------------------------------------- instrumentos
static func _kick(out: PackedFloat32Array, t0: float, a: float, f_end: float) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	for k in int(0.32 * SR):
		var t := k / SR
		var f := f_end + 110.0 * exp(-t * 28.0)
		ph += f / SR
		out[(i0 + k) % out.size()] += sin(ph * TAU) * exp(-t * 9.0) * a

static func _snare(out: PackedFloat32Array, t0: float, a: float, rng: RandomNumberGenerator) -> void:
	var i0 := int(t0 * SR)
	var y := 0.0
	for k in int(0.22 * SR):
		var t := k / SR
		var r := rng.randf() * 2.0 - 1.0
		y += 0.6 * (r - y)
		out[(i0 + k) % out.size()] += (y * 0.8 * exp(-t * 16.0) + sin(t * TAU * 190.0) * exp(-t * 30.0) * 0.5) * a

static func _clap(out: PackedFloat32Array, t0: float, a: float, rng: RandomNumberGenerator) -> void:
	var i0 := int(t0 * SR)
	for k in int(0.2 * SR):
		var t := k / SR
		var bursts := 1.0 if t < 0.03 else 0.0
		var env := maxf(exp(-fmod(t, 0.01) * 300.0) * bursts, exp(-t * 18.0) * 0.7)
		out[(i0 + k) % out.size()] += (rng.randf() * 2.0 - 1.0) * env * a * 0.7

static func _hat(out: PackedFloat32Array, t0: float, a: float, open: bool, rng: RandomNumberGenerator) -> void:
	var i0 := int(t0 * SR)
	var y := 0.0
	var dec := 14.0 if open else 60.0
	for k in int((0.18 if open else 0.05) * SR):
		var t := k / SR
		var r := rng.randf() * 2.0 - 1.0
		y += 0.5 * (r - y)
		out[(i0 + k) % out.size()] += (r - y) * exp(-t * dec) * a

static func _tom(out: PackedFloat32Array, t0: float, a: float, f: float) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	for k in int(0.25 * SR):
		var t := k / SR
		ph += (f * (1.0 + 0.5 * exp(-t * 20.0))) / SR
		out[(i0 + k) % out.size()] += sin(ph * TAU) * exp(-t * 11.0) * a

static func _bass(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float, wave: int) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	var y := 0.0
	for k in int(dur * SR):
		var t := k / SR
		ph += f / SR
		var p := fmod(ph, 1.0)
		var s := sin(p * TAU)
		if wave == 1:
			s = p * 2.0 - 1.0
		elif wave == 2:
			s = sin(p * TAU) + 0.35 * sin(p * TAU * 2.0)
		y += 0.18 * (s - y)
		var env := minf(1.0, t * 200.0) * minf(1.0, (dur - t) * 40.0)
		out[(i0 + k) % out.size()] += y * env * a

static func _bass808(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	for k in int(dur * SR):
		var t := k / SR
		ph += f / SR
		out[(i0 + k) % out.size()] += tanh(sin(ph * TAU) * 2.0) * exp(-t * 2.5) * a * minf(1.0, (dur - t) * 30.0)

static func _pad(out: PackedFloat32Array, t0: float, dur: float, fs: Array, a: float) -> void:
	var i0 := int(t0 * SR)
	var phs := []
	for f in fs:
		phs.append([0.0, 0.0])
	var y := 0.0
	for k in int(dur * SR):
		var t := k / SR
		var s := 0.0
		for j in fs.size():
			var f: float = fs[j]
			phs[j][0] += f / SR
			phs[j][1] += f * 1.006 / SR
			s += (fmod(phs[j][0], 1.0) * 2.0 - 1.0) + (fmod(phs[j][1], 1.0) * 2.0 - 1.0)
		y += 0.05 * (s - y)
		var env := minf(1.0, t / 0.4) * minf(1.0, (dur - t) / 0.4)
		out[(i0 + k) % out.size()] += y * env * a * 0.5

static func _pluck(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float, kind: int) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	for k in int(dur * SR):
		var t := k / SR
		ph += f / SR
		var s := sin(ph * TAU) + 0.4 * sin(ph * TAU * 2.0) * exp(-t * 8.0) + (0.25 * sin(ph * TAU * 3.0) if kind == 2 else 0.0)
		out[(i0 + k) % out.size()] += s * exp(-t * (6.0 if kind != 1 else 4.0)) * a * minf(1.0, t * 400.0)

static func _marimba(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float) -> void:
	var i0 := int(t0 * SR)
	for k in int(dur * SR):
		var t := k / SR
		var s := sin(t * TAU * f) + 0.3 * sin(t * TAU * f * 4.0) * exp(-t * 25.0)
		out[(i0 + k) % out.size()] += s * exp(-t * 7.0) * a * minf(1.0, t * 600.0)

static func _rhodes(out: PackedFloat32Array, t0: float, dur: float, fs: Array, a: float) -> void:
	var i0 := int(t0 * SR)
	for k in int(dur * SR):
		var t := k / SR
		var s := 0.0
		for f in fs:
			s += sin(t * TAU * f + 0.6 * sin(t * TAU * f) * exp(-t * 3.0))
		var trem := 0.85 + 0.15 * sin(t * TAU * 4.5)
		out[(i0 + k) % out.size()] += s * exp(-t * 1.2) * trem * a * minf(1.0, t * 300.0) * minf(1.0, (dur - t) * 20.0)

static func _power(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float) -> void:
	var i0 := int(t0 * SR)
	var ph := [0.0, 0.0, 0.0]
	var fr := [f, f * 1.5, f * 2.0]
	var y := 0.0
	for k in int(dur * SR):
		var t := k / SR
		var s := 0.0
		for j in 3:
			ph[j] += fr[j] / SR
			s += fmod(ph[j], 1.0) * 2.0 - 1.0
		s = tanh(s * 3.0)
		y += 0.3 * (s - y)
		out[(i0 + k) % out.size()] += y * a * minf(1.0, (dur - t) * 60.0) * (0.7 + 0.3 * exp(-t * 6.0))

static func _lead(out: PackedFloat32Array, t0: float, dur: float, f: float, a: float) -> void:
	var i0 := int(t0 * SR)
	var ph := 0.0
	for k in int(dur * SR):
		var t := k / SR
		ph += f * (1.0 + 0.008 * sin(t * TAU * 6.0)) / SR
		var s := tanh((fmod(ph, 1.0) * 2.0 - 1.0) * 2.0)
		out[(i0 + k) % out.size()] += s * a * minf(1.0, t * 100.0) * minf(1.0, (dur - t) * 30.0)

static func _stab(out: PackedFloat32Array, t0: float, dur: float, fs: Array, a: float) -> void:
	var i0 := int(t0 * SR)
	for k in int(dur * SR):
		var t := k / SR
		var s := 0.0
		for f in fs:
			s += fmod(t * f, 1.0) * 2.0 - 1.0
		out[(i0 + k) % out.size()] += s * exp(-t * 9.0) * a * 0.6

static func _accordion(out: PackedFloat32Array, t0: float, dur: float, fs: Array, a: float) -> void:
	var i0 := int(t0 * SR)
	for k in int(dur * SR):
		var t := k / SR
		var s := 0.0
		for f in fs:
			var p1 := fmod(t * f, 1.0)
			var p2 := fmod(t * f * 1.004, 1.0)
			s += (0.5 - absf(p1 - 0.5)) * 4.0 - 1.0 + (1.0 if p2 < 0.3 else -0.43)
		out[(i0 + k) % out.size()] += s * a * 0.5 * minf(1.0, t * 60.0) * minf(1.0, (dur - t) * 25.0) * (0.85 + 0.15 * sin(t * TAU * 5.5))

# ---------------------------------------------------------------- locutor ("embromation")
## sílabas com pulso glotal + 3 formantes (vogais) e consoantes em ruído, entonação de locutor
## animado (sobe no começo de cada frase, desce no fim); 2,5–3,5 s
static func _dj_voice(seed: int, station_i := 0) -> AudioStreamWAV:
	var V := [[800.0, 1200.0, 2700.0], [480.0, 850.0, 2600.0], [340.0, 750.0, 2500.0], [520.0, 1750.0, 2600.0], [310.0, 2250.0, 3000.0]]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var syl := []
	var t := 0.0
	var phrases := rng.randi_range(2, 3)
	for p in phrases:
		var ns := rng.randi_range(5, 9)
		for s in ns:
			var d := rng.randf_range(0.1, 0.17)
			syl.append({"t": t, "d": d, "v": rng.randi_range(0, 4), "c": rng.randf() < 0.75, "k": float(s) / ns})
			t += d
		t += rng.randf_range(0.18, 0.3)
	var dur := t + 0.2
	var n := int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	var f0b := rng.randf_range(105.0, 135.0) if rng.randf() < 0.6 else rng.randf_range(190.0, 230.0)
	var st := [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0]]
	var ph := 0.0
	var nb := 0.0
	var si := 0
	for i in n:
		var tt := i / SR
		while si < syl.size() - 1 and tt > syl[si].t + syl[si].d:
			si += 1
		var sy: Dictionary = syl[si]
		var lt: float = (tt - sy.t) / sy.d
		var inside: bool = lt >= 0.0 and lt <= 1.0
		var f0: float = f0b * (1.25 - 0.35 * sy.k) * (1.0 + 0.06 * sin(tt * 9.0))
		ph += f0 / SR
		var g := fmod(ph, 1.0)
		var src := ((0.5 - 0.5 * cos(PI * g / 0.6)) if g < 0.6 else cos(PI * (g - 0.6) / 0.8)) * 2.0 - 0.6
		nb += 0.6 * ((rng.randf() * 2.0 - 1.0) - nb)
		var cons: bool = sy.c and lt < 0.22
		var env := 0.0
		if inside:
			env = minf(1.0, lt / 0.12) * minf(1.0, (1.0 - lt) / 0.2)
		var exc := nb * 0.9 if cons else src
		var s := 0.0
		var fv: Array = V[sy.v]
		for j in 3:
			var fa: float = fv[j] * (1.12 if f0b > 180.0 else 1.0)
			var r := exp(-PI * [80.0, 100.0, 150.0][j] / SR)
			var w := TAU * fa / SR
			var yv: float = (1.0 - r) * exc + 2.0 * r * cos(w) * st[j][0] - r * r * st[j][1]
			st[j][1] = st[j][0]
			st[j][0] = yv
			s += yv * [1.0, 0.6, 0.25][j]
		out[i] = s * env
	# "rádio": banda estreita (corta graves e agudos) e normaliza
	var lp := 0.0
	var hp := 0.0
	var mx := 0.001
	for i in n:
		lp += 0.45 * (out[i] - lp)
		hp += 0.03 * (lp - hp)
		out[i] = lp - hp
		mx = maxf(mx, absf(out[i]))
	for i in n:
		out[i] = tanh(out[i] / mx * 1.6) * 0.8
	# vinheta: 3 notas (sino) próprias de cada rádio antes da voz
	var jg: Array = [[72, 76, 79], [76, 79, 84], [64, 67, 71], [69, 72, 76], [67, 71, 74]][station_i % 5]
	var jn := int(0.75 * SR)
	var jout := PackedFloat32Array()
	jout.resize(jn)
	for q in 3:
		var f0 := _hz(float(jg[q]))
		var i0 := int(q * 0.16 * SR)
		for k in jn - i0:
			var tt := k / SR
			jout[i0 + k] += (sin(tt * TAU * f0) + 0.35 * sin(tt * TAU * f0 * 2.0) * exp(-tt * 6.0)) * exp(-tt * 4.5) * 0.3
	jout.append_array(out)
	out = jout
	var w := _wav(out)
	w.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return w


# ---------------------------------------------------------------- painel do rádio (ao lado do minimapa)
var _panel: Control
var _panel_t := 0.0
var _sub_t := 0.0
const LOGO_W := 132.0
const LOGO_H := 62.0

func _make_panel() -> void:
	_panel = Control.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.draw.connect(_draw_panel)
	main.hud.add_child(_panel)

func _panel_tick(dt: float) -> void:
	_panel_t = maxf(0.0, _panel_t - dt)
	_sub_t = maxf(0.0, _sub_t - dt)
	if not _in_car:
		_panel_t = 0.0
		_sub_t = 0.0
	_panel.visible = _panel_t > 0.0
	if _panel.visible:
		_panel.queue_redraw()

func _draw_panel() -> void:
	var hud = main.hud
	var c: Vector2 = hud.mm_center()
	var r: float = hud.mm_radius()
	var o := Vector2(c.x + r + 14.0, c.y - r * 0.15)
	var a := clampf(_panel_t / 0.4, 0.0, 1.0)
	_logo(o, station, a)
	if _sub_t > 0.0 and _msg != "":
		var f := ThemeDB.fallback_font
		var fs := 17
		var full := f.get_string_size(_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var w := minf(full + 16.0, 440.0)
		var lines := 1 if full + 16.0 <= 440.0 else 2
		var box := Rect2(o + Vector2(0, LOGO_H + 6.0), Vector2(w, 10.0 + 23.0 * lines))
		_panel.draw_rect(box, Color(0, 0, 0, 0.55 * a))
		_panel.draw_multiline_string(f, box.position + Vector2(8, 19), _msg, HORIZONTAL_ALIGNMENT_LEFT, w - 16.0, fs, 2, Color(1.0, 0.92, 0.6, a))

## logos desenhados (sem imagem): cada estação com cor, símbolo e letreiro próprios
func _logo(o: Vector2, st: int, a: float) -> void:
	var p := _panel
	var f := ThemeDB.fallback_font
	var rr := Rect2(o, Vector2(LOGO_W, LOGO_H))
	if st < 0:
		p.draw_rect(rr, Color(0.08, 0.08, 0.09, 0.8 * a))
		p.draw_rect(rr, Color(0.5, 0.5, 0.5, a), false, 2.0)
		p.draw_string(f, o + Vector2(14, 38), "RÁDIO OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.7, 0.7, 0.7, a))
		return
	var ctr := o + Vector2(31, LOGO_H * 0.5)
	match st:
		0:   # BAILE: alto-falante pulsando, magenta e amarelo
			p.draw_rect(rr, Color(0.35, 0.02, 0.3, 0.9 * a))
			p.draw_circle(ctr, 23, Color(1.0, 0.2, 0.75, a))
			p.draw_circle(ctr, 15, Color(0.15, 0.0, 0.12, a))
			p.draw_circle(ctr, 7, Color(1.0, 0.85, 0.1, a))
			p.draw_string(f, o + Vector2(60, 30), "BAILE", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1.0, 0.85, 0.1, a))
			p.draw_string(f, o + Vector2(62, 52), "103.3", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, a))
		1:   # POP: estrela rosa e azul
			p.draw_rect(rr, Color(0.1, 0.3, 0.75, 0.9 * a))
			var pts := PackedVector2Array()
			for i in 10:
				var ang := -PI * 0.5 + i * PI / 5.0
				pts.append(ctr + Vector2(cos(ang), sin(ang)) * (24.0 if i % 2 == 0 else 10.0))
			p.draw_colored_polygon(pts, Color(1.0, 0.45, 0.75, a))
			p.draw_string(f, o + Vector2(60, 34), "POP", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1, 1, 1, a))
			p.draw_string(f, o + Vector2(62, 54), "98.7 FM", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.8, 0.9, a))
		2:   # ROCK: raio vermelho no preto
			p.draw_rect(rr, Color(0.04, 0.04, 0.04, 0.92 * a))
			p.draw_rect(rr, Color(0.85, 0.1, 0.05, a), false, 3.0)
			var bolt := PackedVector2Array([ctr + Vector2(4, -26), ctr + Vector2(-12, 3), ctr + Vector2(-1, 3), ctr + Vector2(-6, 26), ctr + Vector2(12, -5), ctr + Vector2(1, -5), ctr + Vector2(8, -26)])
			p.draw_colored_polygon(bolt, Color(1.0, 0.2, 0.08, a))
			p.draw_string(f, o + Vector2(58, 32), "ROCK", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1, a))
			p.draw_string(f, o + Vector2(60, 52), "PESADO 91.1", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.5, 0.4, a))
		3:   # LO-FI: lua e estrelinhas no roxo
			p.draw_rect(rr, Color(0.16, 0.1, 0.3, 0.9 * a))
			p.draw_circle(ctr, 19, Color(1.0, 0.92, 0.7, a))
			p.draw_circle(ctr + Vector2(8, -6), 16, Color(0.16, 0.1, 0.3, a))
			for q in 3:
				p.draw_circle(ctr + Vector2(-18 + q * 16, 22 - q * 9), 1.6, Color(1, 1, 1, a))
			p.draw_string(f, o + Vector2(58, 32), "lo-fi", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(0.85, 0.8, 1.0, a))
			p.draw_string(f, o + Vector2(60, 52), "88.5 madrugada", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.7, 0.95, a))
		4:   # FORRÓ & BREGA: sanfona laranja
			p.draw_rect(rr, Color(0.6, 0.25, 0.02, 0.9 * a))
			for q in 5:
				var x := ctr.x - 20 + q * 10
				p.draw_rect(Rect2(x, ctr.y - 16 + (q % 2) * 4, 8, 32 - (q % 2) * 8), Color(0.95, 0.85, 0.3, a) if q % 2 == 0 else Color(0.5, 0.1, 0.05, a))
			p.draw_string(f, o + Vector2(58, 30), "FORRÓ", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1.0, 0.95, 0.7, a))
			p.draw_string(f, o + Vector2(60, 52), "& BREGA 105.9", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, a))
	p.draw_rect(rr, Color(1, 1, 1, 0.25 * a), false, 1.5)
