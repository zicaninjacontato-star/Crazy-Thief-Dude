extends Node
## Lote 41 — medidor de desempenho VERDADEIRO.
## Mede o tempo real entre quadros com um relógio monotônico (Time.get_ticks_usec), sem usar o
## delta do jogo (que o Godot limita a 2 passos de física = 0,05 s e por isso "travava" em 20 FPS).
##
## Fases de um quadro (Godot 4.3, modelo de threads padrão = tudo na thread principal):
##   fim do render anterior → [entrada/sistema] → [física: N passos = scripts _physics_process + motor]
##   → [lógica: _process de todos os nós] → [pós: call_deferred, nós apagados] → [render: montagem
##   e envio dos comandos + espera do driver/vsync] → fim do render
## Marcas: este nó roda ANTES de todos (prioridade mínima) e o filho `_End` DEPOIS de todos
## (prioridade máxima); o render é marcado pelos sinais frame_pre_draw/frame_post_draw.
##
## Modos: 0 desligado (nenhuma medição por quadro; só o FPS que o próprio motor conta, 1×/s),
##        1 simples (só o relógio: ~10 leituras de relógio por quadro),
##        2 completo (+ CPU do render e GPU medidos pelo Godot, draw calls e objetos).

var main: Node
var mode := 0
var build_id := "dev"
var vp_rid: RID

# ---- marcas do quadro em andamento (µs)
var _t_end_prev := 0
var _t_phys0 := 0
var _t_step0 := 0
var _phys_sc := 0
var _steps := 0
var _t_proc0 := 0
var _t_proc1 := 0
var _t_r0 := 0
var _measuring_rs := false

# ---- histórico recente (anel) para o contador na tela
const RING := 2048
const F_FT := 0       # duração real do quadro (ms)
const F_PRE := 1      # entrada/sistema antes da física
const F_PHYS := 2     # física total (todos os passos)
const F_PHSC := 3     # parte dos scripts _physics_process
const F_STEPS := 4    # passos de física no quadro
const F_PROC := 5     # lógica (_process)
const F_POST := 6     # pós-processo (call_deferred, exclusão de nós)
const F_REND := 7     # bloco do render na thread principal (inclui espera do driver/vsync)
const F_RCPU := 8     # CPU do render medida pelo Godot (preparo + viewport)   (modo 2)
const F_GPU := 9      # GPU medida pelo Godot (consultas de tempo)              (modo 2)
const F_DC := 10      # draw calls                                              (modo 2)
const F_OBJ := 11     # objetos desenhados                                      (modo 2)
const F_SETUP := 12   # preparo do render na CPU (culling etc.), medido pelo Godot SEM custo extra (todos os modos)
const NF := 13
var _ring: Array = []          # NF × PackedFloat32Array(RING)
var _head := 0
var _count := 0

# ---- gravação (diagnóstico)
var recording := false
var rec: Array = []            # NF × PackedFloat32Array

# ---- linha do tempo da sessão: FPS real por segundo desde a abertura (funciona com o medidor desligado)
var timeline := PackedFloat32Array()     # quadros terminados em cada segundo de relógio desde a abertura (0 = nenhum quadro)
var long_frames: Array = []              # [segundo, duração em s] dos quadros acima de 1 s
var events: Array = []                   # [segundo, texto]
var _tl_sec := 0
var _tl_cnt := 0
var _tl_prev := 0
var _t_boot := 0

# ---- contador na tela
var _layer: CanvasLayer
var _panel: PanelContainer
var _label: Label
var _ui_t := 0.0
var gpu_seen := false          # alguma leitura de GPU > 0 nesta sessão

class _End extends Node:
	var pm
	func _process(_dt: float) -> void:
		pm._t_proc1 = Time.get_ticks_usec()
	func _physics_process(_dt: float) -> void:
		pm._phys_sc += Time.get_ticks_usec() - pm._t_step0

func _init() -> void:
	for i in NF:
		var a := PackedFloat32Array()
		a.resize(RING)
		_ring.append(a)

func _ready() -> void:
	_t_boot = Time.get_ticks_usec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -2000000000
	process_physics_priority = -2000000000
	var e := _End.new()
	e.pm = self
	e.process_mode = Node.PROCESS_MODE_ALWAYS
	e.process_priority = 2000000000
	e.process_physics_priority = 2000000000
	add_child(e)
	# marcas no INÍCIO de cada fase pelos sinais da árvore: este nó é criado antes de tudo, então a
	# conexão dele roda antes de qualquer código que retoma com "await process_frame/physics_frame"
	# (antes esse código caía na fase errada: o reset do mundo ao renascer aparecia como "motor da física")
	get_tree().process_frame.connect(_on_tree_process)
	get_tree().physics_frame.connect(_on_tree_physics)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)
	vp_rid = get_viewport().get_viewport_rid()
	_make_ui()
	set_mode(mode)

func mark(text: String) -> void:
	events.append([(Time.get_ticks_usec() - _t_boot) / 1e6, text])

func set_mode(m: int) -> void:
	mode = clampi(m, 0, 2)
	var want_rs := mode == 2 or (recording and _rec_rs)
	if want_rs != _measuring_rs:
		_measuring_rs = want_rs
		RenderingServer.viewport_set_measure_render_time(vp_rid, want_rs)
	if _panel:
		_panel.visible = mode > 0 and not _hide_ui
	_count = 0
	_head = 0

var _hide_ui := false
func hide_overlay(h: bool) -> void:
	_hide_ui = h
	if _panel:
		_panel.visible = mode > 0 and not h

# ------------------------------------------------------------------ marcas
func _on_tree_physics() -> void:
	if mode == 0 and not recording:
		return
	var now := Time.get_ticks_usec()
	if _steps == 0:
		_t_phys0 = now
	_t_step0 = now
	_steps += 1

func _on_tree_process() -> void:
	if mode == 0 and not recording:
		return
	_t_proc0 = Time.get_ticks_usec()

func _process(dt: float) -> void:
	# linha do tempo (sempre, custo desprezível): cada quadro conta no segundo de relógio em que terminou;
	# segundos sem nenhum quadro (carregamento travado) entram como 0. Não usa o delta do jogo (é limitado).
	var tn := Time.get_ticks_usec()
	var sec := int((tn - _t_boot) / 1000000)
	if sec > _tl_sec:
		if timeline.size() < 7200:
			timeline.append(_tl_cnt)
		for k in range(_tl_sec + 1, sec):
			if timeline.size() < 7200:
				timeline.append(0)
		_tl_sec = sec
		_tl_cnt = 0
	_tl_cnt += 1
	if _tl_prev > 0 and tn - _tl_prev > 1000000 and long_frames.size() < 60:
		long_frames.append([(_tl_prev - _t_boot) / 1e6, (tn - _tl_prev) / 1e6])
	_tl_prev = tn
	if mode == 0 and not recording:
		return
	_ui_t -= dt / maxf(Engine.time_scale, 0.01)
	if _ui_t <= 0.0 and mode > 0 and _panel and _panel.visible:
		_ui_t = 0.5
		_label.text = overlay_text()

func _on_pre_draw() -> void:
	if mode == 0 and not recording:
		return
	_t_r0 = Time.get_ticks_usec()

func _on_post_draw() -> void:
	if mode == 0 and not recording:
		_t_end_prev = 0
		_steps = 0
		_phys_sc = 0
		return
	var now := Time.get_ticks_usec()
	# só fecha um quadro completo (com início, lógica e render medidos em ordem)
	if _t_end_prev > 0 and _t_proc0 > _t_end_prev and _t_proc1 >= _t_proc0 and _t_r0 >= _t_proc1:
		var row := PackedFloat32Array()
		row.resize(NF)
		var start: int = _t_phys0 if _steps > 0 and _t_phys0 > _t_end_prev else _t_proc0
		row[F_FT] = (now - _t_end_prev) / 1000.0
		row[F_PRE] = (start - _t_end_prev) / 1000.0
		row[F_PHYS] = ((_t_proc0 - _t_phys0) / 1000.0) if _steps > 0 and _t_phys0 > _t_end_prev else 0.0
		row[F_PHSC] = _phys_sc / 1000.0
		row[F_STEPS] = _steps
		row[F_PROC] = (_t_proc1 - _t_proc0) / 1000.0
		row[F_POST] = (_t_r0 - _t_proc1) / 1000.0
		row[F_REND] = (now - _t_r0) / 1000.0
		row[F_SETUP] = RenderingServer.get_frame_setup_time_cpu()
		if _measuring_rs:
			row[F_RCPU] = RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
			var g := RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
			row[F_GPU] = g
			if g > 0.0:
				gpu_seen = true
			row[F_DC] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			row[F_OBJ] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
		else:
			row[F_RCPU] = -1.0
			row[F_GPU] = -1.0
			row[F_DC] = -1.0
			row[F_OBJ] = -1.0
		for i in NF:
			_ring[i][_head] = row[i]
		_head = (_head + 1) % RING
		_count = mini(_count + 1, RING)
		if recording:
			for i in NF:
				rec[i].append(row[i])
	_t_end_prev = now
	_steps = 0
	_phys_sc = 0

# ------------------------------------------------------------------ gravação
var _rec_rs := false
func rec_start(measure_rs: bool) -> void:
	rec = []
	for i in NF:
		rec.append(PackedFloat32Array())
	recording = true
	_rec_rs = measure_rs
	set_mode(mode)

func rec_stop() -> Array:
	recording = false
	_rec_rs = false
	set_mode(mode)
	return rec

# ------------------------------------------------------------------ estatística
## resumo de uma série de quadros (colunas como em `rec`); só números medidos
static func summarize(cols: Array) -> Dictionary:
	var ft: PackedFloat32Array = cols[F_FT]
	var n := ft.size()
	var r := {"n": n}
	if n == 0:
		return r
	var tot := 0.0
	for v in ft:
		tot += v
	var s := ft.duplicate()
	s.sort()
	r.total_s = tot / 1000.0
	r.fps = n / (tot / 1000.0)
	r.avg = tot / n
	r.p50 = s[int(n * 0.50)]
	r.p95 = s[mini(n - 1, int(n * 0.95))]
	r.p99 = s[mini(n - 1, int(n * 0.99))]
	r.max = s[n - 1]
	r.min = s[0]
	# travadas: quadro > 50 ms E > 2,5× a mediana
	var lim := maxf(50.0, r.p50 * 2.5)
	var st := 0
	var st100 := 0
	var st250 := 0
	for v in ft:
		if v > lim: st += 1
		if v > 100.0: st100 += 1
		if v > 250.0: st250 += 1
	r.stutter = st
	r.stutter_lim = lim
	r.over100 = st100
	r.over250 = st250
	# desvio padrão (oscilação)
	var var_ := 0.0
	for v in ft:
		var_ += (v - r.avg) * (v - r.avg)
	r.sd = sqrt(var_ / n)
	for k in [[F_PRE, "pre"], [F_PHYS, "phys"], [F_PHSC, "phys_sc"], [F_STEPS, "steps"], [F_PROC, "proc"], [F_POST, "post"], [F_REND, "rend"], [F_SETUP, "setup"]]:
		var a: PackedFloat32Array = cols[k[0]]
		var t2 := 0.0
		for v in a:
			t2 += v
		r[k[1]] = t2 / n
	r.phys_eng = r.phys - r.phys_sc
	# ritmo do jogo: tempo de jogo simulado (passos × 1/40 s) ÷ tempo real
	r.rhythm = (r.steps * n / float(Engine.physics_ticks_per_second)) / (tot / 1000.0)
	# medidas do Godot (só quando ativas: valores ≥ 0)
	for k in [[F_RCPU, "rcpu"], [F_GPU, "gpu"], [F_DC, "dc"], [F_OBJ, "obj"]]:
		var a: PackedFloat32Array = cols[k[0]]
		var t3 := 0.0
		var m := 0
		var pos := 0
		for v in a:
			if v >= 0.0:
				t3 += v
				m += 1
				if v > 0.0: pos += 1
		r[k[1]] = (t3 / m) if m > 0 else -1.0
		r[k[1] + "_pos"] = pos
		r[k[1] + "_m"] = m
	if r.rcpu >= 0.0:
		r.wait = r.rend - r.rcpu
	return r

## últimas `secs` segundos do anel
func recent(secs: float) -> Array:
	var cols: Array = []
	for i in NF:
		cols.append(PackedFloat32Array())
	var acc := 0.0
	var k := 0
	while k < _count and acc < secs * 1000.0:
		var idx := (_head - 1 - k + RING) % RING
		for i in NF:
			cols[i].append(_ring[i][idx])
		acc += _ring[F_FT][idx]
		k += 1
	return cols

static func f1(v: float) -> String:
	return ("%.1f" % v).replace(".", ",")

func overlay_text() -> String:
	var r := summarize(recent(5.0))
	if int(r.get("n", 0)) < 3:
		return "medindo… · b" + build_id
	var t := "FPS %s real · quadro %s ms · P95 %s · P99 %s · máx %s ms · travadas %d (5 s) · ritmo %d%% · b%s" % [
		f1(r.fps), f1(r.avg), f1(r.p95), f1(r.p99), f1(r.max), r.stutter, int(round(r.rhythm * 100.0)), build_id]
	if mode == 2:
		t += "\nfísica %s ms (%s passos: scripts %s + motor %s) · lógica %s · pós %s · entrada %s" % [
			f1(r.phys), f1(r.steps), f1(r.phys_sc), f1(r.phys_eng), f1(r.proc), f1(r.post), f1(r.pre)]
		var g := ("GPU %s ms" % f1(r.gpu)) if r.gpu > 0.0 else "GPU: não medida (o driver não devolveu tempo)"
		t += "\nrender %s ms na thread principal (CPU do render %s · espera driver/vsync %s) · %s · DC %d · obj %d" % [
			f1(r.rend), f1(r.rcpu), f1(r.get("wait", 0.0)), g, int(r.dc), int(r.obj)]
	return t

# ------------------------------------------------------------------ tela
func _make_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 95
	add_child(_layer)
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.6)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(6)
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.position.y = 4
	_layer.add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color(0.95, 1, 0.9))
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.text = "medindo…"
	_panel.add_child(_label)
	_panel.visible = false

# ------------------------------------------------------------------ informações do aparelho
static func read_file(p: String) -> String:
	if not FileAccess.file_exists(p):
		return ""
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return ""
	var s := f.get_as_text().strip_edges()
	f.close()
	return s

## temperaturas lidas do sistema (Android/Linux). Muitos aparelhos bloqueiam a leitura: aí volta vazio.
static func temps() -> Dictionary:
	var out := {}
	var bt := read_file("/sys/class/power_supply/battery/temp")
	if bt.is_valid_int():
		out["bateria"] = int(bt) / 10.0
	for i in 64:
		var base := "/sys/class/thermal/thermal_zone%d/" % i
		var tp := read_file(base + "type")
		if tp == "":
			if i > 4 and not DirAccess.dir_exists_absolute(base):
				break
			continue
		var v := read_file(base + "temp")
		if not v.is_valid_int():
			continue
		var c := int(v)
		var deg: float = c / 1000.0 if absi(c) > 1000 else float(c)
		if deg <= -40.0 or deg > 150.0:
			continue
		var low := tp.to_lower()
		if low.contains("cpu") or low.contains("soc") or low.contains("gpu") or low.contains("battery") or low.contains("ap") or low.contains("skin") or low.contains("board") or low.contains("mtk"):
			out[tp] = deg
	return out

## frequência atual de cada núcleo (MHz); vazio se o sistema não deixar ler
static func cpu_freqs() -> Array:
	var a: Array = []
	for i in 12:
		var v := read_file("/sys/devices/system/cpu/cpu%d/cpufreq/scaling_cur_freq" % i)
		if v == "":
			if i >= OS.get_processor_count():
				break
			a.append(-1)
			continue
		a.append(int(v) / 1000)
	return a
