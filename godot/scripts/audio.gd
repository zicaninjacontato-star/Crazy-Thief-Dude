extends Node
static var prof_on := false
static var prof_us := 0
## Sons sintetizados no próprio jogo (sem arquivos de áudio): motor contínuo, sirene da polícia,
## batida, impacto em pedestre, grito, passos e buzina.

const RATE := 22050.0
const GEN := 16000.0     # motor e sirene (gerados em tempo real): taxa menor = menos trabalho por quadro

var engine_p: AudioStreamPlayer
var engine_pb: AudioStreamGeneratorPlayback
var siren_p: AudioStreamPlayer
var siren_pb: AudioStreamGeneratorPlayback
var eng_phase := 0.0
var eng_phase2 := 0.0
var eng_rpm := 0.0
var eng_vol := 0.0
var eng_target_rpm := 0.0
var eng_target_vol := 0.0
var sir_phase := 0.0
var sir_t := 0.0
var sir_vol := 0.0
var sir_target := 0.0
var sounds := {}
var amb_city: AudioStreamPlayer
var amb_sea: AudioStreamPlayer

## ambiente: 0..1 de cidade e de mar (o main calcula pela posição)
func set_ambient(city: float, sea: float) -> void:
	if amb_city == null:
		return
	amb_city.volume_db = linear_to_db(maxf(0.0005, city * 0.8))
	amb_sea.volume_db = linear_to_db(maxf(0.0005, sea * 0.7))

func _loop_player(w: AudioStreamWAV) -> AudioStreamPlayer:
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = w.data.size() / 2
	var p := AudioStreamPlayer.new()
	p.stream = w
	p.volume_db = -60.0
	add_child(p)
	p.play()
	return p

var _pending: Array = []     # [nome, Callable]: sons gerados aos poucos depois de carregar

func _ready() -> void:
	engine_p = _gen_player()
	siren_p = _gen_player()
	engine_pb = engine_p.get_stream_playback()
	siren_pb = siren_p.get_stream_playback()
	# sons básicos: gerados em threads de fundo ENQUANTO a cidade é montada (antes ~1,3 s parado na
	# tela de carregamento); o main espera `collect()` terminar antes de liberar o jogo
	_job("crash", _noise_burst.bind(0.45, 0.06, 900.0, 0.9))
	for k in [1, 2, 3]:
		_job("hit", _thud.bind(k), true)
		_job("punch", _punch.bind(k), true)
	_job("horn", _horn)
	_job("cash", _chime)
	_job("door", _noise_burst.bind(0.18, 0.003, 260.0, 1.3))
	_job("explosion", _boom)
	_job("splash", _noise_burst.bind(0.7, 0.02, 2500.0, 0.8))
	_job("bones", _bones)
	_job("rocket", _noise_burst.bind(0.9, 0.05, 1200.0, 0.6))
	_job("swoosh", _noise_burst.bind(0.15, 0.04, 2200.0, 0.4))
	_job("kick", _punch.bind(4), true)
	_job("kick", _punch.bind(5), true)
	_job("reload", _clicks.bind([0.0, 0.35, 0.7], 0.95))
	_job("click", _clicks.bind([0.0], 0.15))
	_job("stroke", _noise_burst.bind(0.35, 0.05, 1800.0, 0.5))
	_job("glass", _noise_burst.bind(0.5, 0.001, 6000.0, 0.7))
	_job("whoosh", _whoosh)
	_job("skid", _skid_loop)
	for surf in ["road", "grass", "sand", "wood", "water"]:
		for v in 4:
			_job("step_" + surf, _step.bind(surf, v), true)
	_job("shot", _gun.bind("pistol", 0))
	for w in ["pistol", "smg", "shotgun", "rifle", "sniper"]:
		_job("shot_" + w, _gun.bind(w, 0), true)
		_job("shot_" + w, _gun.bind(w, 1), true)
	_job("@city", _city_loop)
	_job("@sea", _sea_loop)
	_job("rain", _rain_loop)
	_job("thunder", _thunder)
	# vozes, baleia, tanque e caça: gerados aos poucos (não atrasam o carregamento)
	var specs := _voice_specs()
	sounds["scream"] = []
	for i in specs.size():
		_pending.append(["scream", _voice.bind(specs[i], 100 + i)])
	_pending.append(["whale", _whale])
	_pending.append(["squid", _monster])
	_pending.append(["tank", _tank_shot])
	_pending.append(["jet", _jet])
	_pending.append(["jet_loop", _jet_loop])
	_pending.append(["rotor_loop", _rotor_loop])
	_pending.append(["horror", _horror])
	_pending.append(["train_loop", _train_loop])
	_pending.append(["horn_loop", _horn_loop])
	sounds["drill"] = []
	for k in 2:
		_pending.append(["drill", _drill.bind(k)])
	sounds["bark"] = []
	for k in 3:
		_pending.append(["bark", _bark.bind(k)])
	sounds["whine"] = []
	_pending.append(["whine", _bark.bind(9)])
	sounds["beep"] = _tone([[0.0, 0.09, 1209.0, 697.0]], 0.12)
	sounds["ring"] = _tone([[0.0, 1.0, 440.0, 480.0], [3.0, 4.0, 440.0, 480.0]], 4.2)
	sounds["busy"] = _tone([[0.0, 0.25, 480.0, 620.0], [0.5, 0.75, 480.0, 620.0], [1.0, 1.25, 480.0, 620.0]], 1.3)
	sounds["shutter"] = _clicks([0.0, 0.06], 0.18)
	if not async_gen:
		collect()

func _gen_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var g := AudioStreamGenerator.new()
	g.mix_rate = GEN
	g.buffer_length = 0.12
	p.stream = g
	p.volume_db = -6.0
	add_child(p)
	p.play()
	return p

## rpm 0..1, throttle 0..1, on = jogador está num carro
func set_engine(on: bool, rpm: float, throttle: float) -> void:
	eng_target_rpm = rpm
	eng_target_vol = (0.16 + throttle * 0.22) if on else 0.0

func set_siren(on: bool, dist: float) -> void:
	# Lote 47: ouve de longe, mas baixinho, e cresce chegando perto (antes caía em linha reta:
	# a 60 m ainda estava pela metade do volume)
	var k := 1.0 / (1.0 + pow(maxf(0.0, dist) / 14.0, 1.5))
	sir_target = (k * 0.35 if dist < 280.0 else 0.0) if on else 0.0

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(_dt: float) -> void:
	if not prof_on:
		_process_body(_dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(_dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(_dt: float) -> void:
	_fill_engine()
	_fill_siren()
	# sons pesados (vozes, baleia, turbina...) são gerados numa thread de fundo, um de cada vez:
	# antes cada um travava o quadro por dezenas de ms nos primeiros segundos de jogo
	if not _pending.is_empty() and not _job_running:
		_job_running = true
		var job: Array = _pending.pop_front()
		WorkerThreadPool.add_task(_run_job.bind(job), false, "som")

## jogos de som da abertura: [nome, Callable, lista?] → resultado no índice (mutex: várias threads)
var _jobs: Array = []
var _res: Array = []
var _left := 0
var _mx := Mutex.new()
var _collected := false
var async_gen := true        # false nos testes (--shot): gera tudo na hora, como antes
func _job(name: String, fn: Callable, list := false) -> void:
	var i := _jobs.size()
	_jobs.append([name, fn, list])
	_res.append(null)
	if not async_gen:
		_res[i] = fn.call()
		return
	_mx.lock()
	_left += 1
	_mx.unlock()
	WorkerThreadPool.add_task(func():
		var w = fn.call()
		_mx.lock()
		_res[i] = w
		_left -= 1
		_mx.unlock(), true, "som")

## true quando todos os sons da abertura ficaram prontos (e já foram guardados em `sounds`)
func collect() -> bool:
	if _collected:
		return true
	_mx.lock()
	var left := _left
	_mx.unlock()
	if left > 0:
		return false
	for i in _jobs.size():
		var j: Array = _jobs[i]
		var w = _res[i]
		if j[0] == "@city":
			amb_city = _loop_player(w)
		elif j[0] == "@sea":
			amb_sea = _loop_player(w)
		elif j[2]:
			if not sounds.has(j[0]):
				sounds[j[0]] = []
			sounds[j[0]].append(w)
		else:
			sounds[j[0]] = w
	sounds["step"] = sounds["step_road"]
	_jobs.clear()
	_res.clear()
	_collected = true
	return true

var _job_running := false
func _run_job(job: Array) -> void:
	var w = job[1].call()
	call_deferred("_job_done", job[0], w)

func _job_done(name: String, w) -> void:
	if sounds.get(name) is Array:
		sounds[name].append(w)
	else:
		sounds[name] = w
	_job_running = false

func _fill_engine() -> void:
	# otimização: sem som de motor (a pé) não gera amostras
	if eng_vol < 0.0005 and eng_target_vol <= 0.0:
		return
	var n := engine_pb.get_frames_available()
	var buf := PackedVector2Array()
	buf.resize(n)
	for i in n:
		eng_rpm = lerpf(eng_rpm, eng_target_rpm, 0.0004)
		eng_vol = lerpf(eng_vol, eng_target_vol, 0.0008)
		var f := 38.0 + eng_rpm * 150.0
		eng_phase = fmod(eng_phase + f / GEN, 1.0)
		eng_phase2 = fmod(eng_phase2 + f * 0.5 / GEN, 1.0)
		# dente de serra + sub-harmônico + ruído: ronco de motor
		var s := (eng_phase * 2.0 - 1.0) * 0.55 + sin(eng_phase2 * TAU) * 0.45 + (randf() * 2.0 - 1.0) * 0.08
		s = clampf(s * 1.4, -1.0, 1.0) * eng_vol
		buf[i] = Vector2(s, s)
	engine_pb.push_buffer(buf)

func _fill_siren() -> void:
	if sir_vol < 0.0005 and sir_target <= 0.0:
		return
	var n := siren_pb.get_frames_available()
	var buf := PackedVector2Array()
	buf.resize(n)
	for i in n:
		sir_vol = lerpf(sir_vol, sir_target, 0.0005)
		sir_t += 1.0 / GEN
		var sweep := (sin(sir_t * TAU * 0.33) * 0.5 + 0.5)
		var f := lerpf(620.0, 1350.0, sweep)
		sir_phase = fmod(sir_phase + f / GEN, 1.0)
		var tri := absf(sir_phase * 4.0 - 2.0) - 1.0
		var s := tri * sir_vol
		buf[i] = Vector2(s, s)
	siren_pb.push_buffer(buf)

func play(name: String, pos = null, vol_db := 0.0) -> void:
	if not sounds.has(name):
		return
	var st = sounds[name]
	if st is Array:
		if st.is_empty():
			return
		st = st[randi() % st.size()]
	var pitch := randf_range(0.93, 1.07)
	if pos == null:
		var p := AudioStreamPlayer.new()
		p.stream = st
		p.volume_db = vol_db
		p.pitch_scale = pitch
		add_child(p)
		p.play()
		p.finished.connect(p.queue_free)
	else:
		var p3 := AudioStreamPlayer3D.new()
		p3.stream = st
		p3.volume_db = vol_db
		p3.pitch_scale = pitch
		p3.unit_size = 8.0
		p3.max_distance = 140.0
		get_tree().current_scene.add_child(p3)
		p3.global_position = pos
		p3.play()
		p3.finished.connect(p3.queue_free)

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.stereo = false
	w.data = data
	return w

## ossos quebrando: estalos secos em sequência + baque surdo
func _bones() -> AudioStreamWAV:
	var n := int(0.55 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var cracks := [0.0, 0.05, 0.09, 0.16, 0.2, 0.31]
	for c in cracks:
		var i0 := int(c * RATE)
		var amp := randf_range(0.6, 1.0)
		for i in int(0.018 * RATE):
			if i0 + i < n:
				var e := exp(-i / (0.0035 * RATE))
				out[i0 + i] += (randf() * 2.0 - 1.0) * amp * e
	var y := 0.0
	for i in int(0.25 * RATE):
		y += 0.04 * ((randf() * 2.0 - 1.0) - y)
		out[i] += y * 3.0 * exp(-i / (0.07 * RATE))
	return _wav(out)

## Lote 46: parafusadeira/furadeira da oficina: motor que acelera (dente de serra + harmônicos),
## chiado das engrenagens no ritmo do motor e o "tac-tac" do parafuso; 2 apertos seguidos
func _drill(v: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7100 + v
	var bursts: Array = [[0.0, 0.55 + 0.15 * v], [0.75 + 0.1 * v, 1.25 + 0.2 * v]]
	var dur: float = bursts[1][1] + 0.25
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var y := 0.0
	var f_top: float = 360.0 + 60.0 * v
	for b in bursts:
		var t0: float = b[0]
		var t1: float = b[1]
		for i in range(int(t0 * RATE), mini(n, int((t1 + 0.22) * RATE))):
			var t: float = i / RATE - t0
			var on: bool = t < t1 - t0
			# acelera em 0,12 s; ao soltar o gatilho desacelera em 0,2 s
			var f: float = f_top * (minf(1.0, 0.25 + t / 0.12) if on else maxf(0.0, 1.0 - (t - (t1 - t0)) / 0.2))
			f *= 1.0 + 0.02 * sin(TAU * 7.0 * t)
			ph = fmod(ph + f / RATE, 1.0)
			var saw: float = ph * 2.0 - 1.0
			var mot: float = saw * 0.35 + sin(TAU * ph * 2.0) * 0.2 + sin(TAU * ph * 3.0) * 0.1
			y += 0.35 * ((rng.randf() * 2.0 - 1.0) - y)
			var grit: float = y * (0.5 + 0.5 * sin(TAU * ph * 4.0)) * 0.5
			# carga: o parafuso aperta no fim de cada burst (motor "segura" e engasga)
			var load: float = clampf((t - (t1 - t0) * 0.6) / ((t1 - t0) * 0.4), 0.0, 1.0) if on else 0.0
			var tac: float = 0.0
			if load > 0.0 and fmod(t, 0.05) < 0.006:
				tac = (rng.randf() * 2.0 - 1.0) * 0.6
			var env: float = minf(1.0, t / 0.01) * (1.0 if on else maxf(0.0, 1.0 - (t - (t1 - t0)) / 0.2))
			out[i] += tanh((mot * (1.0 - 0.3 * load) + grit + tac) * 1.6) * env * 0.55
	return _wav(out)

func _noise_burst(dur: float, attack: float, lp_hz: float, gain: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := clampf(lp_hz / RATE * 6.28, 0.01, 1.0)
	var y := 0.0
	for i in n:
		var t := i / RATE
		var env := minf(1.0, t / maxf(attack, 0.0005)) * exp(-t * 6.0 / dur)
		y += a * ((randf() * 2.0 - 1.0) - y)
		out[i] = y * env * gain * 2.2
	return _wav(out)

func _horn() -> AudioStreamWAV:
	var dur := 0.5
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / RATE
		# duas notas (como buzina de carro) com harmônicos suaves e leve saturação
		var s := 0.0
		for f in [415.0, 520.0]:
			s += sin(TAU * f * t) + 0.45 * sin(TAU * f * 2.0 * t) + 0.2 * sin(TAU * f * 3.0 * t)
		s = tanh(s * 0.9) * 0.6
		out[i] = s * minf(1.0, t / 0.015) * minf(1.0, (dur - t) / 0.05) * 0.5
	return _wav(out)

## Lote 55: buzina contínua (motorista morto caído em cima): mesmo timbre da buzina, 1 s em laço
## (415 e 520 Hz fecham ciclos inteiros em 1 s: o laço não estala)
func _horn_loop() -> AudioStreamWAV:
	var n := int(RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / RATE
		var s := 0.0
		for f in [415.0, 520.0]:
			s += sin(TAU * f * t) + 0.45 * sin(TAU * f * 2.0 * t) + 0.2 * sin(TAU * f * 3.0 * t)
		out[i] = tanh(s * 0.9) * 0.3
	var wv := _wav(out)
	wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wv.loop_begin = 0
	wv.loop_end = n
	return wv

## latido: 1–2 "au" (pulso glotal grave com formantes de cachorro e ruído áspero); seed 9 = ganido
func _bark(seed: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4400 + seed
	var whine := seed == 9
	var n_b := 1 if whine else 1 + rng.randi() % 2
	var bl := 0.5 if whine else 0.16
	var dur := n_b * (bl + 0.11) + 0.05
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f0 := rng.randf_range(260.0, 420.0) * (2.2 if whine else 1.0)
	var ph := 0.0
	var y := 0.0
	var b1 := 0.0
	var b2 := 0.0
	for i in n:
		var t := i / RATE
		var k := int(t / (bl + 0.11))
		var lt := t - k * (bl + 0.11)
		if k >= n_b or lt > bl:
			out[i] = 0.0
			continue
		var env := minf(1.0, lt / 0.008) * pow(1.0 - lt / bl, 1.6)
		var f := f0 * (1.0 + 0.5 * exp(-lt * 30.0)) * (1.0 - 0.25 * lt / bl)
		if whine:
			f = f0 * (1.0 + 0.25 * sin(lt * 9.0)) * (1.0 - 0.3 * lt / bl)
		ph += f / RATE
		var g := pow(fmod(ph, 1.0), 3.0) * 2.0 - 0.5      # pulso glotal
		y += 0.35 * ((rng.randf() * 2.0 - 1.0) - y)
		var src := g + y * (0.15 if whine else 0.55)
		# 2 formantes ressonantes simples (~700 Hz e ~1500 Hz)
		b1 += (src - b1) * 0.22
		b2 += (b1 - b2) * 0.5
		var s := (b1 * 1.2 + (src - b1) * 0.45 + b2 * 0.3) * env
		out[i] = clampf(tanh(s * 1.6) * 0.7, -1.0, 1.0)
	return _wav(out)

func _chime() -> AudioStreamWAV:
	var dur := 0.35
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / RATE
		var f := 1320.0 if t < 0.12 else 1760.0
		out[i] = sin(TAU * f * t) * exp(-t * 7.0) * 0.4
	return _wav(out)

func _boom() -> AudioStreamWAV:
	var dur := 1.6
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := i / RATE
		y += 0.08 * ((randf() * 2.0 - 1.0) - y)
		y2 += 0.5 * ((randf() * 2.0 - 1.0) - y2)
		var low := sin(TAU * 45.0 * t * (1.0 - t * 0.3)) * exp(-t * 3.0)
		out[i] = clampf((y * 6.0 + low * 0.9) * exp(-t * 2.2) + y2 * exp(-t * 25.0) * 0.8, -1.0, 1.0)
	return _wav(out)

func _clicks(times: Array, dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for tt in times:
		var i0 := int(tt * RATE)
		for i in int(0.04 * RATE):
			if i0 + i < n:
				var t := i / RATE
				out[i0 + i] += (randf() * 2.0 - 1.0) * exp(-t * 120.0) * 0.9 + sin(TAU * 2400.0 * t) * exp(-t * 200.0) * 0.4
	return _wav(out)

func _whale() -> AudioStreamWAV:
	var dur := 2.5
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := i / RATE
		var f := 180.0 + sin(t * 1.3) * 60.0 + t * 30.0
		ph += f / RATE
		out[i] = sin(TAU * ph) * sin(PI * t / dur) * 0.5 + sin(TAU * ph * 2.01) * 0.12 * sin(PI * t / dur)
	return _wav(out)

## cidade (12 s em loop): ronco grave de motores (harmônicos, não ruído), carros passando com
## efeito Doppler, burburinho de gente conversando, passos, pássaros e buzina distante
func _city_loop() -> AudioStreamWAV:
	var dur := 12.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# trânsito parado/andando ao longe: soma de motores em marcha lenta (periódico em 12 s)
	for e in 5:
		var f := rng.randf_range(28.0, 46.0)
		f = roundf(f * dur) / dur
		var amp := rng.randf_range(0.012, 0.022)
		var ph := rng.randf() * TAU
		for i in n:
			var t := i / RATE
			var s := sin(TAU * f * t + ph) + 0.5 * sin(TAU * f * 2.0 * t + ph) + 0.25 * sin(TAU * f * 3.0 * t)
			out[i] += s * amp * (0.7 + 0.3 * sin(TAU * t / dur * (e + 1)))
	# carros passando (Doppler): motor + pneu num envelope curto
	var y := 0.0
	for k in 7:
		var t0 := rng.randf_range(0.0, dur)
		var len_ := rng.randf_range(2.2, 3.6)
		var f0 := rng.randf_range(55.0, 95.0)
		var amp := rng.randf_range(0.05, 0.1)
		var ph := 0.0
		for i in int(len_ * RATE):
			var idx := (int(t0 * RATE) + i) % n
			var tt := i / RATE
			var u := tt / len_ * 2.0 - 1.0          # -1..1, passa no meio
			var env := 1.0 / (1.0 + u * u * 18.0)
			var fd := f0 * (1.0 - 0.12 * clampf(u * 3.0, -1.0, 1.0))
			ph += fd / RATE
			y += 0.35 * ((rng.randf() * 2.0 - 1.0) - y)
			var eng := sin(TAU * ph) * 0.6 + sin(TAU * ph * 2.0) * 0.3 + sin(TAU * ph * 3.0) * 0.12
			out[idx] += (eng * 0.7 + y * 0.35) * env * amp
	# burburinho: muitas sílabas sobrepostas com vogais diferentes
	var vow := [[800.0, 1150.0], [500.0, 1700.0], [450.0, 800.0], [300.0, 2200.0], [650.0, 1100.0]]
	for k in 90:
		var t0 := rng.randf_range(0.0, dur)
		var f0 := rng.randf_range(110.0, 150.0) if rng.randf() < 0.5 else rng.randf_range(190.0, 260.0)
		var syl := rng.randi_range(2, 6)
		var amp := rng.randf_range(0.006, 0.016)
		var st := t0
		for sy in syl:
			var len_ := rng.randf_range(0.09, 0.2)
			var fm: Array = vow[rng.randi() % vow.size()]
			var ph := 0.0
			for i in int(len_ * RATE):
				var idx := (int(st * RATE) + i) % n
				var tt := i / RATE
				var env := sin(PI * tt / len_)
				var fx := f0 * (1.0 + 0.08 * sin(tt * 9.0 + k))
				ph += fx / RATE
				var g := fmod(ph, 1.0)
				var src := (1.0 - g) * (1.0 - g) - 0.33
				out[idx] += (src * 0.5 + sin(TAU * fm[0] * tt) * 0.25 * src + sin(TAU * fm[1] * tt) * 0.12 * src) * env * amp
			st += len_ + rng.randf_range(0.02, 0.08)
	# pássaros
	for k in 6:
		var t0 := rng.randf_range(0.0, dur - 0.4)
		for c2 in rng.randi_range(2, 4):
			var ts := t0 + c2 * 0.13
			var f := rng.randf_range(2800.0, 4200.0)
			for i in int(0.07 * RATE):
				var idx := (int(ts * RATE) + i) % n
				var tt := i / RATE
				out[idx] += sin(TAU * (f + tt * 9000.0) * tt) * sin(PI * tt / 0.07) * 0.025
	# buzinas distantes
	for hb0 in [3.1, 8.7]:
		var hb := int(hb0 * RATE)
		for i in int(0.4 * RATE):
			var tt := i / RATE
			out[(hb + i) % n] += (sin(TAU * 410.0 * tt) + sin(TAU * 520.0 * tt)) * 0.018 * minf(1.0, tt * 30.0) * minf(1.0, (0.4 - tt) * 20.0)
	return _wav(out)

## mar (8 s em loop): ondas batendo (ruído com envelope lento), vento e gaivotas
func _sea_loop() -> AudioStreamWAV:
	var dur := 8.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var w := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for i in n:
		var t := i / RATE
		y += 0.09 * ((rng.randf() * 2.0 - 1.0) - y)
		w += 0.01 * ((rng.randf() * 2.0 - 1.0) - w)
		var wave := pow(0.5 + 0.5 * sin(t * TAU / 4.0 - 1.2), 3.0) * 0.8 + pow(0.5 + 0.5 * sin(t * TAU / 8.0 * 3.0), 4.0) * 0.4
		out[i] = y * wave * 0.9 + w * 2.5 * 0.25
	for k in 3:
		var t0 := rng.randf_range(0.5, dur - 1.0)
		for i in int(0.5 * RATE):
			var idx := int(t0 * RATE) + i
			var tt := i / RATE
			var f := 1800.0 - tt * 1400.0 + sin(tt * 60.0) * 120.0
			out[idx] += sin(TAU * f * tt) * sin(PI * tt / 0.5) * 0.05
	return _wav(out)

## chuva (1e): ruído claro filtrado + gotas estalando, em loop de 3 s
func _rain_loop() -> AudioStreamWAV:
	var dur := 3.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var r := rng.randf() * 2.0 - 1.0
		y += 0.55 * (r - y)
		y2 += 0.06 * (r - y2)
		out[i] = (y - y2) * 0.32 + y2 * 0.4
	for k in 260:
		var i0 := rng.randi_range(0, n - 200)
		var amp := rng.randf_range(0.04, 0.16)
		for j in 120:
			out[i0 + j] += (rng.randf() * 2.0 - 1.0) * amp * exp(-j / 18.0)
	# emenda suave do loop
	var f := int(0.05 * RATE)
	for i in f:
		var t := float(i) / f
		out[i] = out[i] * t + out[n - f + i] * (1.0 - t)
	return _wav(out)

## trovão (1e): estalo + ronco grave que rola e some
func _thunder() -> AudioStreamWAV:
	var dur := 4.5
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := i / RATE
		var r := rng.randf() * 2.0 - 1.0
		y += 0.04 * (r - y)
		y2 += 0.25 * (r - y2)
		var env := exp(-t * 0.9) * (0.6 + 0.4 * sin(t * 5.3) * sin(t * 1.7 + 1.0))
		var crack := exp(-t * 9.0) * 0.6
		out[i] = clampf(y * 6.0 * env + y2 * crack, -1.0, 1.0) * 0.9
	return _wav(out)

func _whoosh() -> AudioStreamWAV:
	var dur := 1.2
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	for i in n:
		var t := i / RATE
		y += 0.15 * ((randf() * 2.0 - 1.0) - y)
		out[i] = y * pow(sin(PI * t / dur), 2.0) * 1.6
	return _wav(out)

# ---------------------------------------------------------------- impactos
## pancada no corpo (dano): baque grave curto, sem chiado
func _thud(seed: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31
	var dur := 0.22
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var f := rng.randf_range(70.0, 110.0)
	var y := 0.0
	for i in n:
		var t := i / RATE
		y += 0.12 * ((rng.randf() * 2.0 - 1.0) - y)
		out[i] = (sin(TAU * f * t * (1.0 - t * 1.5)) * exp(-t * 28.0) * 0.9 + y * exp(-t * 45.0) * 1.6) * 0.8
	return _wav(out)

## soco/chute: estalo seco + corpo
func _punch(seed: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 57
	var dur := 0.2
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var f := rng.randf_range(90.0, 140.0) * (0.8 if seed > 3 else 1.0)
	for i in n:
		var t := i / RATE
		y += 0.5 * ((rng.randf() * 2.0 - 1.0) - y)
		out[i] = clampf(y * exp(-t * 90.0) * 1.4 + sin(TAU * f * t) * exp(-t * 30.0) * 0.9, -1.0, 1.0) * 0.85
	return _wav(out)

## passos por piso (4 variações cada)
func _step(surf: String, v: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(surf) + v * 13
	var dur: float = {"road": 0.09, "grass": 0.16, "sand": 0.2, "wood": 0.14, "water": 0.3}[surf]
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	var f := rng.randf_range(0.9, 1.15)
	for i in n:
		var t := i / RATE
		var w := rng.randf() * 2.0 - 1.0
		match surf:
			"road":
				# calcanhar no asfalto: estalo agudo + leve arrasto
				y += 0.6 * (w - y)
				out[i] = (y - y2) * exp(-t * 70.0) * 0.9 + sin(TAU * 180.0 * f * t) * exp(-t * 60.0) * 0.25
				y2 = y
			"grass":
				# folhas amassando: estalinhos espalhados, abafados
				y += 0.25 * (w - y)
				var crackle := 1.0 if rng.randf() < 0.05 else 0.25
				out[i] = y * crackle * sin(PI * t / dur) * 0.9
			"sand":
				# areia: chiado granular grave
				y += 0.12 * (w - y)
				out[i] = y * (0.5 + 0.5 * absf(sin(t * 260.0 * f))) * sin(PI * t / dur) * 1.6
			"wood":
				# madeira oca: ressonância
				y += 0.4 * (w - y)
				out[i] = (sin(TAU * 140.0 * f * t) * 0.6 + sin(TAU * 310.0 * f * t) * 0.3) * exp(-t * 26.0) + y * exp(-t * 80.0) * 0.5
			"water":
				y += 0.3 * (w - y)
				out[i] = y * sin(PI * t / dur) * 0.8 + sin(TAU * (500.0 + t * 1800.0) * t) * exp(-t * 20.0) * 0.12
	return _wav(out)

# ---------------------------------------------------------------- armas
## cada arma tem estampido, corpo e cauda (eco) próprios
func _gun(w: String, v: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(w) + v * 7
	var P: Array = {
		"pistol": [0.45, 55.0, 160.0, 0.55, 0.25],
		"smg": [0.3, 75.0, 190.0, 0.45, 0.18],
		"shotgun": [0.9, 22.0, 85.0, 1.0, 0.45],
		"rifle": [0.75, 40.0, 120.0, 0.8, 0.4],
		"sniper": [1.4, 26.0, 95.0, 1.0, 0.6]}[w]
	var dur: float = P[0]
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var yl := 0.0
	for i in n:
		var t := i / RATE
		var wv := rng.randf() * 2.0 - 1.0
		y += 0.7 * (wv - y)
		yl += 0.06 * (wv - yl)
		var crack: float = y * exp(-t * P[1] * 3.0) * 1.3
		var body: float = (sin(TAU * P[2] * t * (1.0 - t)) * 0.7 + yl * 4.0) * exp(-t * P[1] * 0.6) * P[3]
		var tail: float = yl * 3.0 * exp(-t * 6.0 / dur) * P[4] * (1.0 - exp(-t * 40.0))
		out[i] = clampf(crack + body + tail, -1.0, 1.0) * 0.85
	# eco (prédios): cópia atrasada e abafada
	var dl := int(rng.randf_range(0.09, 0.14) * RATE)
	for i in range(n - 1, dl, -1):
		out[i] += out[i - dl] * 0.28
	return _wav(out)

func _tank_shot() -> AudioStreamWAV:
	var w := _boom()
	return w

func _jet() -> AudioStreamWAV:
	var dur := 4.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := i / RATE
		var w := randf() * 2.0 - 1.0
		y += 0.25 * (w - y)
		y2 += 0.03 * (w - y2)
		var u := t / dur * 2.0 - 1.0
		var env := 1.0 / (1.0 + u * u * 6.0)
		out[i] = (y * 0.7 + y2 * 4.0) * env * 0.8
	return _wav(out)

## turbina contínua (loop sem emenda) para os caças do exército
func _jet_loop() -> AudioStreamWAV:
	var dur := 2.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := i / RATE
		var w := randf() * 2.0 - 1.0
		y += 0.3 * (w - y)
		y2 += 0.025 * (w - y2)
		var whine := sin(TAU * 1850.0 * t) * 0.05 + sin(TAU * 2770.0 * t) * 0.03
		out[i] = y * 0.55 + y2 * 3.6 + whine
	# emenda suave: o fim cruza com o começo
	var fade := int(0.1 * RATE)
	for i in fade:
		var k := float(i) / fade
		out[n - fade + i] = out[n - fade + i] * (1.0 - k) + out[i] * k
	var w := _wav(out)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = fade
	w.loop_end = n
	return w

## Lote 45: helicóptero passando ao longe — batida das pás (~11 Hz) sobre ronco grave, em laço
func _rotor_loop() -> AudioStreamWAV:
	var dur := 2.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := i / RATE
		var w := randf() * 2.0 - 1.0
		y += 0.12 * (w - y)
		y2 += 0.02 * (w - y2)
		var slap := pow(maxf(0.0, sin(TAU * 11.0 * t)), 6.0)
		out[i] = y * (0.25 + slap * 1.6) + y2 * 2.4 + sin(TAU * 55.0 * t) * 0.08 * (0.5 + slap)
	var fade := int(0.1 * RATE)
	for i in fade:
		var k := float(i) / fade
		out[n - fade + i] = out[n - fade + i] * (1.0 - k) + out[i] * k
	var wv := _wav(out)
	wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wv.loop_begin = fade
	wv.loop_end = n
	return wv

## pneu cantando (freada/derrapagem): chiado agudo com tom que oscila, em laço sem emenda
func _skid_loop() -> AudioStreamWAV:
	# Lote 40: o tom senoidal com vibrato parecia "gato gemendo". Agora é RUÍDO filtrado (como pneu
	# de verdade): 2 faixas ressonantes (~1,9 kHz e ~3,3 kHz) sobre chiado, com aspereza irregular
	# (borracha agarrando e soltando) e sem nenhuma oscilação de altura.
	var dur := 1.6
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rs := RandomNumberGenerator.new()
	rs.seed = 4477
	var bp := []
	for fc in [1900.0, 3300.0]:
		var w0: float = TAU * fc / RATE
		var q := 7.0
		var al := sin(w0) / (2.0 * q)
		var a0 := 1.0 + al
		bp.append({"b0": al / a0, "b2": -al / a0, "a1": -2.0 * cos(w0) / a0, "a2": (1.0 - al) / a0, "x1": 0.0, "x2": 0.0, "y1": 0.0, "y2": 0.0})
	var hp := 0.0
	var px := 0.0
	var grit := 1.0
	var gt := 0.0
	for i in n:
		var x := rs.randf() * 2.0 - 1.0
		var o := 0.0
		for k in bp.size():
			var f: Dictionary = bp[k]
			var y: float = f.b0 * x + f.b2 * f.x2 - f.a1 * f.y1 - f.a2 * f.y2
			f.x2 = f.x1
			f.x1 = x
			f.y2 = f.y1
			f.y1 = y
			o += y * (1.0 if k == 0 else 0.6)
		hp = 0.7 * (hp + x - px)       # chiado agudo
		px = x
		gt -= 1.0
		if gt <= 0.0:
			gt = rs.randf_range(80.0, 400.0)
			grit = rs.randf_range(0.7, 1.0)
		out[i] = (o * 1.9 + hp * 0.12) * grit
	var fade := int(0.1 * RATE)
	for i in fade:
		var k := float(i) / fade
		out[n - fade + i] = out[n - fade + i] * (1.0 - k) + out[i] * k
	var wv := _wav(out)
	wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wv.loop_begin = fade
	wv.loop_end = n
	return wv

## Lote 54: trem andando (laço de 2 s): ronco grave de motor elétrico + chiado de trilho e o
## "tá-tum tá-tum" das rodas passando nas emendas (2 batidas por segundo)
func _train_loop() -> AudioStreamWAV:
	var dur := 2.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rs := RandomNumberGenerator.new()
	rs.seed = 9191
	var lp := 0.0
	var lp2 := 0.0
	var hp := 0.0
	var px := 0.0
	var clacks := [0.0, 0.16, 1.0, 1.16]
	for i in n:
		var t := i / RATE
		var x := rs.randf() * 2.0 - 1.0
		lp += (x - lp) * 0.02          # ronco grave
		lp2 += (lp - lp2) * 0.05
		hp = 0.85 * (hp + x - px)
		px = x
		var hum := sin(TAU * 62.0 * t) * 0.10 + sin(TAU * 124.0 * t) * 0.05 + sin(TAU * 310.0 * t) * 0.02
		var o := lp2 * 2.6 + hum + hp * 0.025
		for ct in clacks:
			var dt: float = t - float(ct)
			if dt >= 0.0 and dt < 0.09:
				var e := exp(-dt * 55.0)
				o += (sin(TAU * 95.0 * dt) * 0.55 + (rs.randf() - 0.5) * 0.5) * e
		out[i] = o * 0.75
	var fade := int(0.08 * RATE)
	for i in fade:
		var k := float(i) / fade
		out[n - fade + i] = out[n - fade + i] * (1.0 - k) + out[i] * k
	var wv := _wav(out)
	wv.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wv.loop_begin = fade
	wv.loop_end = n
	return wv

## freada/derrapagem do carro do jogador: k 0..1 (0 = silêncio)
var _skid_p: AudioStreamPlayer
var _skid_v := 0.0
func set_skid(k: float, dt: float) -> void:
	_skid_v = move_toward(_skid_v, k, dt * (6.0 if k > _skid_v else 4.0))
	if _skid_p == null:
		if _skid_v < 0.01 or not sounds.has("skid"):
			return
		_skid_p = AudioStreamPlayer.new()
		_skid_p.stream = sounds["skid"]
		add_child(_skid_p)
	if _skid_v < 0.01:
		if _skid_p.playing:
			_skid_p.stop()
		return
	if not _skid_p.playing:
		_skid_p.play()
	_skid_p.volume_db = linear_to_db(_skid_v * 0.55)
	_skid_p.pitch_scale = 0.85 + _skid_v * 0.25

## som contínuo preso a um nó (turbina, motor): devolve o player para ajustar volume/tom
func attach_loop(node: Node3D, name: String, vol_db := 0.0, max_d := 600.0) -> AudioStreamPlayer3D:
	if not sounds.has(name):
		return null
	var p3 := AudioStreamPlayer3D.new()
	p3.stream = sounds[name]
	p3.volume_db = vol_db
	p3.unit_size = 45.0
	p3.max_distance = max_d
	p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	node.add_child(p3)
	p3.play()
	return p3

## rugido grave do tubarão gigante
## tons de telefone: [[início, fim, f1, f2], ...] (duas frequências somadas, como no aparelho)
func _tone(parts: Array, dur: float) -> AudioStreamWAV:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := i / RATE
		for p in parts:
			if t >= p[0] and t < p[1]:
				var e := minf(1.0, minf(t - p[0], p[1] - t) * 60.0)
				out[i] = (sin(TAU * p[2] * t) + sin(TAU * p[3] * t)) * 0.22 * e
	return _wav(out)

## 666: zumbido grave dissonante, batidas de coração e um "grito" que cresce
func _horror() -> AudioStreamWAV:
	var dur := 7.0
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	for i in n:
		var t := i / RATE
		y += 0.02 * ((randf() * 2.0 - 1.0) - y)
		var drone := sin(TAU * 41.0 * t) * 0.35 + sin(TAU * 43.5 * t) * 0.3 + sin(TAU * 61.7 * t + sin(t * 3.0)) * 0.2
		var hb := 0.0
		var bt := fmod(t, 0.9)
		if bt < 0.08 or (bt > 0.2 and bt < 0.27):
			hb = sin(TAU * 55.0 * t) * 0.9
		var sw := clampf((t - 4.2) / 2.0, 0.0, 1.0)
		var scream := (sin(TAU * (220.0 + t * 60.0) * t) * 0.5 + sin(TAU * (330.0 + t * 90.0) * t) * 0.3) * sw * (0.6 + 0.4 * sin(t * 37.0))
		out[i] = clampf((drone + hb + y * 3.0) * minf(1.0, t / 1.5) * 0.55 + scream * 0.6, -1.0, 1.0)
	return _wav(out)

func _monster() -> AudioStreamWAV:
	var dur := 2.2
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var ph := 0.0
	for i in n:
		var t := i / RATE
		y += 0.05 * ((randf() * 2.0 - 1.0) - y)
		ph += (48.0 + sin(t * 7.0) * 6.0 - t * 8.0) / RATE
		var g := fmod(ph, 1.0)
		out[i] = clampf(((1.0 - g) * 1.4 - 0.5 + y * 5.0) * sin(PI * minf(1.0, t / dur * 1.3)) * 0.7, -1.0, 1.0)
	return _wav(out)

# ---------------------------------------------------------------- vozes (gritos de dor / morte)
## cada NPC sorteia uma: homem/mulher, "aaah" caindo, "ugh" curto, "ai-ai", "nããão", gemido
func _voice_specs() -> Array:
	return [
		{"f0": 150.0, "f1": 95.0, "dur": 0.75, "v": ["a", "a", "o"], "vib": 5.0, "br": 0.25},
		{"f0": 120.0, "f1": 85.0, "dur": 0.28, "v": ["u", "o"], "vib": 0.0, "br": 0.4},
		{"f0": 330.0, "f1": 230.0, "dur": 0.85, "v": ["a", "a", "a"], "vib": 6.5, "br": 0.2},
		{"f0": 280.0, "f1": 260.0, "dur": 0.55, "v": ["a", "i", "a", "i"], "vib": 3.0, "br": 0.15, "gap": true},
		{"f0": 170.0, "f1": 110.0, "dur": 0.9, "v": ["o", "a", "u"], "vib": 4.0, "br": 0.3},
		{"f0": 260.0, "f1": 170.0, "dur": 0.4, "v": ["e", "a"], "vib": 2.0, "br": 0.35},
		{"f0": 105.0, "f1": 80.0, "dur": 0.6, "v": ["a", "u"], "vib": 1.5, "br": 0.45},
		{"f0": 380.0, "f1": 300.0, "dur": 0.7, "v": ["i", "a", "a"], "vib": 7.0, "br": 0.2}]

func _voice(sp: Dictionary, seed: int) -> AudioStreamWAV:
	var V := {"a": [[800.0, 80.0], [1200.0, 90.0], [2700.0, 140.0]], "o": [[480.0, 70.0], [850.0, 90.0], [2600.0, 140.0]],
		"u": [[340.0, 60.0], [750.0, 80.0], [2500.0, 150.0]], "e": [[520.0, 70.0], [1750.0, 100.0], [2600.0, 140.0]], "i": [[310.0, 60.0], [2250.0, 110.0], [3000.0, 160.0]]}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var dur: float = sp.dur
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var fem: bool = sp.f0 > 220.0
	var fs := 1.12 if fem else 1.0
	var st := [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0]]
	var ph := 0.0
	var nb := 0.0
	var vs: Array = sp.v
	for i in n:
		var t := i / RATE
		var k := t / dur
		var f0: float = lerpf(sp.f0, sp.f1, k * k) * (1.0 + 0.04 * sin(t * TAU * sp.vib)) * (1.0 + (rng.randf() - 0.5) * 0.02)
		ph += f0 / RATE
		var g := fmod(ph, 1.0)
		# pulso glotal (Rosenberg) + ruído de respiração
		var src := (0.5 - 0.5 * cos(PI * g / 0.6)) if g < 0.6 else cos(PI * (g - 0.6) / 0.8)
		src = src * 2.0 - 0.6
		nb += 0.5 * ((rng.randf() * 2.0 - 1.0) - nb)
		src += nb * sp.br * (0.6 + k)
		# vogal atual (interpola entre as vogais da lista)
		var pos := k * (vs.size() - 1)
		var ia := mini(int(pos), vs.size() - 1)
		var ib := mini(ia + 1, vs.size() - 1)
		var fr := pos - ia
		var s := 0.0
		for j in 3:
			var fa: float = lerpf(V[vs[ia]][j][0], V[vs[ib]][j][0], fr) * fs
			var bw: float = V[vs[ia]][j][1] * (1.3 if fem else 1.0)
			var r := exp(-PI * bw / RATE)
			var w := TAU * fa / RATE
			var yv: float = (1.0 - r) * src + 2.0 * r * cos(w) * st[j][0] - r * r * st[j][1]
			st[j][1] = st[j][0]
			st[j][0] = yv
			s += yv * [1.0, 0.6, 0.25][j]
		var env := minf(1.0, t / 0.03) * minf(1.0, (dur - t) / (dur * 0.35))
		if sp.get("gap", false):
			env *= 0.25 + 0.75 * clampf(sin(k * PI * 2.0) * 3.0, 0.0, 1.0)
		out[i] = s * env
	# normaliza
	var mx := 0.001
	for v in out:
		mx = maxf(mx, absf(v))
	for i in n:
		out[i] = out[i] / mx * 0.7
	return _wav(out)
