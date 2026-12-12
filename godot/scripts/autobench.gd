extends Node
const Car := preload("res://scripts/car.gd")
## Lote 51 — TESTE AUTOMÁTICO (Pausa → CÓDIGOS). O jogo joga sozinho uma sequência fixa de cenas
## (parado, a pé, dirigindo, noite, chuva, vila, perseguição 3★, explosões, morrer e renascer),
## mede cada quadro com o contador do Lote 49 (CPU por script, GPU, draw calls) e no fim mostra um
## relatório em texto com botão COPIAR (para colar na conversa). O jogo é salvo antes e recarregado
## no fim: nada do teste fica no save.

var main: Node
var running := false
var drive_on := false          # o main não aplica os botões de dirigir enquanto isto estiver ligado
var _cancel := false
var _walk := false
var _drive_v := 12.0
var _lane_z := 0.0
var _layer: CanvasLayer
var _status: Label
var _panel: Control
var report := ""

# medição da cena atual
var rec := false
var _fr: PackedInt32Array = PackedInt32Array()     # duração de cada quadro (us)
var _cpu := 0.0
var _gpu := 0.0
var _rcpu := 0.0
var _n := 0
var _dc := 0
var _tri := 0
var _vdc := 0
var _sdc := 0
var _stri := 0
var _scr := {}                 # soma por script (us)
var _spikes: Array = []        # [ms, texto] dos piores quadros
var results: Array = []

var _total := 23
var SC_SECS := 20.0
var SETTLE := 4.0
const AV_START := Vector3(-230.0, 0.8, -332.6)
const CITY := Vector3(-40.0, 0.5, -96.0)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_environment("AB_SECS") != "":
		SC_SECS = float(OS.get_environment("AB_SECS"))
		SETTLE = 1.0
	process_physics_priority = 500     # depois do main: o comando de dirigir/andar vale neste passo

# ------------------------------------------------------------------ chamado pelo main a cada quadro
func frame(d_us: int, cpu: float, rcpu: float, gpu: float, fr: Dictionary) -> void:
	if not rec:
		return
	_fr.append(d_us)
	_cpu += cpu
	_rcpu += rcpu
	_gpu += gpu
	_n += 1
	_dc += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_tri += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var vpr := get_viewport().get_viewport_rid()
	_vdc += RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	_sdc += RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	_stri += RenderingServer.viewport_get_render_info(vpr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	for k in fr:
		_scr[k] = _scr.get(k, 0) + fr[k]
	if d_us > 150000 and main._lp_rec != null:
		main._lp_rec.append("QUADRO %d ms durante: %s" % [d_us / 1000, main._lp_stage])
	if d_us > 60000:
		_spikes.append([d_us / 1000, main._pk_fmt(fr, 1.0)])
		_spikes.sort_custom(func(a, b): return a[0] > b[0])
		if _spikes.size() > 4:
			_spikes.resize(4)

# ------------------------------------------------------------------ piloto automático
func _physics_process(_dt: float) -> void:
	if not running:
		return
	if _walk and main.player.vehicle == null:
		main.hud.joy = Vector2(0.18, -1.0)
	var c = main.player.vehicle
	if drive_on and c and is_instance_valid(c):
		var v: float = c.linear_velocity.length()
		c.throttle = 0.7 if v < _drive_v else 0.0
		c.brake_in = 0.0
		c.handbrake = false
		# segue a avenida (reta em z = _lane_z, sentido +x)
		var fw: Vector3 = c.global_transform.basis.z
		fw.y = 0.0
		var tgt := Vector3(c.global_position.x + 18.0, 0.0, _lane_z) - Vector3(c.global_position.x, 0.0, c.global_position.z)
		var a: float = fw.normalized().signed_angle_to(tgt.normalized(), Vector3.UP)
		c.steer_in = clampf(a * 1.6, -0.45, 0.45)

# ------------------------------------------------------------------ início
func start() -> void:
	if running:
		return
	if main.player.vehicle == null and main.vehanim.busy():
		return
	main.ui.save_game()
	running = true
	_cancel = false
	_make_ui()
	_run()

func _wait(secs: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0) and not _cancel:
		await get_tree().process_frame

func _leave_vehicle() -> void:
	var c = main.player.vehicle
	drive_on = false
	if c and is_instance_valid(c):
		main.vehanim.cancel()
		main.finish_exit(c, c.global_position + Vector3(0, 0.4, 0) + c.global_transform.basis.x * 2.5)
		await get_tree().process_frame

func _put_on_foot(p: Vector3, yaw: float) -> void:
	await _leave_vehicle()
	var y: float = main.ground_at(Vector3(p.x, 40.0, p.z), [], 0.0)
	main.player.global_position = Vector3(p.x, y + 0.3, p.z)
	main.player.velocity = Vector3.ZERO
	main.cam_yaw = yaw
	main.cam_pitch = -0.25

func _drive_from(p: Vector3, v: float) -> void:
	await _leave_vehicle()
	var c = main._spawn_car(p, PI * 0.5, Color(0.7, 0.1, 0.1), false, "sedan")
	main.player.global_position = c.global_position
	main.vehanim.cancel()
	main.finish_enter(c)
	_lane_z = p.z
	_drive_v = v
	drive_on = true
	main.cam_yaw = -PI * 0.5
	main.cam_pitch = -0.25

var _mb0 := 0
func _scene(name: String) -> void:
	await _wait(SETTLE)
	_fr = PackedInt32Array()
	_cpu = 0.0
	_gpu = 0.0
	_rcpu = 0.0
	_n = 0
	_dc = 0
	_tri = 0
	_vdc = 0
	_sdc = 0
	_stri = 0
	_scr = {}
	_spikes = []
	_mb0 = Car.mid_builds
	rec = true
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(SC_SECS * 1000.0) and not _cancel:
		_status.text = "TESTE AUTOMÁTICO  %d/%d · %s · %d s\nNão toque na tela (CANCELAR no canto)" % [results.size() + 1, _total, name, int(SC_SECS - (Time.get_ticks_msec() - t0) / 1000.0)]
		await get_tree().process_frame
	rec = false
	results.append(_summary(name))

func _pct(arr: PackedInt32Array, p: float) -> float:
	if arr.is_empty():
		return 0.0
	var s := arr.duplicate()
	s.sort()
	return s[clampi(int(s.size() * p), 0, s.size() - 1)] / 1000.0

func _summary(name: String) -> Dictionary:
	var n := maxf(1.0, float(_n))
	var tot := 0
	var b50 := 0
	var b100 := 0
	for d in _fr:
		tot += d
		if d > 50000: b50 += 1
		if d > 100000: b100 += 1
	var cops := 0
	if main.police:
		cops = main.police.cops.size()
	var r := {"name": name, "fps": n / maxf(0.001, tot / 1000000.0), "ms": tot / 1000.0 / n,
		"p95": _pct(_fr, 0.95), "worst": _pct(_fr, 1.0), "b50": b50, "b100": b100,
		"cpu": _cpu / n, "gpu": _gpu / n, "rcpu": _rcpu / n, "dc": _dc / n, "tri": _tri / n,
		"vdc": _vdc / n, "sdc": _sdc / n, "stri": _stri / n,
		"cars": main.cars.size(), "peds": main.peds.size(), "cops": cops,
		"nodes": get_tree().get_node_count(), "res": get_viewport().scaling_3d_scale, "spikes": _spikes.duplicate(),
		"midb": Car.mid_builds - _mb0}
	var ks: Array = _scr.keys()
	ks.sort_custom(func(a, b): return _scr[a] > _scr[b])
	var top: Array = []
	for i in mini(7, ks.size()):
		top.append("%s %.1f" % [ks[i], _scr[ks[i]] / 1000.0 / n])
	r["top"] = " · ".join(top)
	return r

# ------------------------------------------------------------------ roteiro
func _run() -> void:
	results.clear()
	var god0: bool = main.god
	main.god = true
	main._pk_set_on(true)
	var t_start := Time.get_ticks_msec()
	var resp := {}
	# 1. parado no centro
	await _put_on_foot(CITY, PI)
	await _scene("Parado no centro (a pé)")
	# 2. andando
	if not _cancel:
		_walk = true
		await _scene("Andando a pé no centro")
		_walk = false
		main.hud.joy = Vector2.ZERO
	# 3. dirigindo de dia
	if not _cancel:
		await _drive_from(AV_START, 12.0)
		await _scene("Dirigindo na avenida (dia)")
	# 4. dirigindo rápido
	if not _cancel:
		await _drive_from(AV_START + Vector3(0, 0, -0.0), 22.0)
		await _scene("Dirigindo rápido (80 km/h)")
	# 5. noite
	if not _cancel:
		main.tod = 22.0
		await _drive_from(AV_START, 12.0)
		await _scene("Dirigindo à noite")
	# 6. chuva
	if not _cancel and main.weather:
		main.tod = 12.0
		main.weather.set_mode(2)
		await _drive_from(AV_START, 12.0)
		await _scene("Dirigindo com chuva")
		main.weather.set_mode(1)
	# 7. vila
	if not _cancel:
		await _put_on_foot(Vector3(210.0, 0.5, -580.0), PI)
		_walk = true
		await _scene("Andando na vila")
		_walk = false
		main.hud.joy = Vector2.ZERO
	# 8–9. alta velocidade atravessando o miolo da cidade (100 e 120 km/h)
	# O trecho começa na rua oeste da malha e segue pelo corredor z=-96, sem reduzir o limite do carro.
	if not _cancel:
		SC_SECS = 12.0
		await _drive_from(Vector3(-224.0, 0.8, -96.0), 27.8)
		await _scene("Cidade a 100 km/h (trecho reto)")
	if not _cancel:
		await _drive_from(Vector3(-224.0, 0.8, -96.0), 33.3)
		await _scene("Cidade a 120 km/h (trecho reto)")
	SC_SECS = 20.0
	# 10. corrida real: jogador + três adversários com IA, rota e checkpoints
	if not _cancel:
		await _drive_from(AV_START, 18.0)
		main.missions.rent_i = -1
		main.missions._start("race")
		await _wait(6.0) # prepara a largada e deixa os três adversários entrarem em pista
		SC_SECS = 12.0
		await _scene("Corrida: jogador + 3 adversários")
		SC_SECS = 20.0
		main.missions.active = ""
		for racer in main.missions.racers:
			if is_instance_valid(racer.car):
				main.cars.erase(racer.car)
				racer.car.queue_free()
		main.missions.racers.clear()
		main.missions.job_car = null
	# 11–12. perseguição normal e perseguição de 5 estrelas em alta velocidade
	if not _cancel:
		await _drive_from(AV_START, 14.0)
		main._raise_wanted(6) # _raise_wanted limita o nível máximo a 5 estrelas
		if main.police:
			main.police.knows = true
		await _scene("Perseguição 5 estrelas (dirigindo)")
	if not _cancel:
		SC_SECS = 12.0
		await _drive_from(Vector3(-224.0, 0.8, -96.0), 27.8)
		main._raise_wanted(6)
		if main.police:
			main.police.knows = true
		await _scene("Perseguição 5 estrelas + 100 km/h na cidade")
		SC_SECS = 20.0
	# 13. tiroteio / explosões
	if not _cancel:
		await _put_on_foot(CITY, PI)
		main._raise_wanted(1)
		_boom_on = true
		await _scene("Explosões perto + polícia")
		_boom_on = false
	# 14. Lote 58: custo de cada efeito na GPU (mesmo lugar, um efeito desligado por vez; tudo volta no fim)
	if not _cancel:
		await _gpu_ab()
	# 15. morrer e renascer
	if not _cancel:
		resp = await _respawn_test()
	var total := (Time.get_ticks_msec() - t_start) / 1000.0
	main.god = god0
	drive_on = false
	_walk = false
	running = false
	report = _build(resp, total)
	_save_file()
	if main.shot != "":
		print("ABR\n", report)
		get_tree().quit()
	_show_report()

## Lote 58: com a resolução dinâmica travada na escolhida, mede o mesmo ponto de vista com um efeito
## diferente desligado em cada cena. A diferença de GPU para a "base" = custo daquele efeito no aparelho.
func _gpu_ab() -> void:
	await _put_on_foot(CITY, PI)
	_boom_on = false
	var vp := get_viewport()
	var env: Environment = main.world_env
	var sun: DirectionalLight3D = main.sun
	var dyn0: bool = main._res_dyn
	main._res_dyn = false
	var res0: float = main._res_base
	vp.scaling_3d_scale = res0
	main._res_cur = res0
	var sh0: bool = sun.shadow_enabled
	var mode0 := sun.directional_shadow_mode
	var glow0: bool = env.glow_enabled
	var aa0 := vp.screen_space_aa
	var aer0: float = env.fog_aerial_perspective
	var fog0: bool = env.fog_enabled
	var adj0: bool = env.adjustment_enabled
	var cases := [
		["GPU base (tudo como está)", func(): pass],
		["GPU sem sombras", func(): sun.shadow_enabled = false],
		["GPU sombra 1 divisão (não 2)", func(): sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL],
		["GPU sem glow", func(): env.glow_enabled = false],
		["GPU sem FXAA", func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED],
		["GPU sem neblina", func(): env.fog_enabled = false; env.fog_aerial_perspective = 0.0],
		["GPU sem ajuste de cor", func(): env.adjustment_enabled = false],
		["GPU resolução 3D 40%", func(): vp.scaling_3d_scale = 0.4],
		["GPU sem a cidade (prédios/ruas)", func(): main.city.visible = false],
	]
	var secs0 := SC_SECS
	var set0 := SETTLE
	SC_SECS = minf(SC_SECS, 8.0)
	SETTLE = minf(SETTLE, 2.0)
	for cs in cases:
		if _cancel:
			break
		sun.shadow_enabled = sh0
		sun.directional_shadow_mode = mode0
		env.glow_enabled = glow0
		vp.screen_space_aa = aa0
		env.fog_enabled = fog0
		env.fog_aerial_perspective = aer0
		env.adjustment_enabled = adj0
		vp.scaling_3d_scale = res0
		main.city.visible = true
		cs[1].call()
		main.hud.joy = Vector2.ZERO
		await _scene(cs[0])
	sun.shadow_enabled = sh0
	sun.directional_shadow_mode = mode0
	env.glow_enabled = glow0
	vp.screen_space_aa = aa0
	env.fog_enabled = fog0
	env.fog_aerial_perspective = aer0
	env.adjustment_enabled = adj0
	vp.scaling_3d_scale = res0
	main.city.visible = true
	main._res_dyn = dyn0
	SC_SECS = secs0
	SETTLE = set0

var _boom_on := false
var _boom_t := 0.0
func _process(dt: float) -> void:
	if not running or not _boom_on:
		return
	_boom_t -= dt
	if _boom_t <= 0.0:
		_boom_t = 1.6
		var fw := Vector3(sin(main.cam_yaw + PI), 0, cos(main.cam_yaw + PI))
		var p: Vector3 = main.player.global_position - fw * 14.0 + Vector3(randf_range(-5, 5), 0.3, randf_range(-5, 5))
		main.explode_at(p, 5.0, 60.0)

func _respawn_test() -> Dictionary:
	await _leave_vehicle()
	main.god = false
	main.hp = 0.0
	var t0 := Time.get_ticks_msec()
	while (main.ui._resp == null or not is_instance_valid(main.ui._resp)) and Time.get_ticks_msec() - t0 < 20000 and not _cancel:
		_status.text = "TESTE AUTOMÁTICO %d/%d · morrer e renascer" % [_total, _total] + ""
		await get_tree().process_frame
	main._lp_rec = []
	main._lp_stage = "tela de morte"
	if main.ui._resp and is_instance_valid(main.ui._resp):
		main.ui._resp.pressed.emit()
	_mb0 = Car.mid_builds
	_fr = PackedInt32Array()
	_scr = {}
	_spikes = []
	_cpu = 0.0
	_gpu = 0.0
	_rcpu = 0.0
	_n = 0
	_dc = 0
	_tri = 0
	_vdc = 0
	_sdc = 0
	_stri = 0
	rec = true
	var t1 := Time.get_ticks_msec()
	var load_ms := -1
	var seen_load := false
	while Time.get_ticks_msec() - t1 < 25000 and not _cancel:
		if main.ui._load != null:
			seen_load = true
		if load_ms < 0 and main.ui._load == null and (seen_load or Time.get_ticks_msec() - t1 > 4000):
			load_ms = Time.get_ticks_msec() - t1
		if load_ms >= 0 and Time.get_ticks_msec() - t1 > load_ms + 8000:
			break
		await get_tree().process_frame
	rec = false
	main.god = true
	var r := _summary("Renascer (do botão até 8 s depois)")
	r["load_ms"] = load_ms
	r["stages"] = main._lp_rec.duplicate() if main._lp_rec != null else []
	main._lp_rec = null
	results.append(r)
	return r

# ------------------------------------------------------------------ relatório
func _header() -> String:
	var vp := get_viewport()
	var sz: Vector2i = vp.get_visible_rect().size
	var q: int = main.quality
	var s: Dictionary = main.ui.settings
	var lines := PackedStringArray()
	lines.append("== RELATÓRIO DO TESTE AUTOMÁTICO — Crazy Thief Dude b%s ==" % main.build_id)
	lines.append("Aparelho: %s | CPU: %s (%d núcleos) | GPU: %s %s (%s)" % [OS.get_model_name(), OS.get_processor_name(), OS.get_processor_count(),
		RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()])
	lines.append("Sistema: %s %s | tela %dx%d | escala 3D %.0f%% | qualidade %s | população %d | render %s | vsync %s | max_fps %d | física %d Hz" % [
		OS.get_name(), OS.get_version(), sz.x, sz.y, main._res_base * 100.0, ["BAIXO", "MÉDIO", "ALTO"][clampi(q, 0, 2)],
		int(s.get("pop", 2)), str(s.get("render", "?")), ["off", "on", "adapt", "mailbox"][clampi(DisplayServer.window_get_vsync_mode(), 0, 3)],
		Engine.max_fps, Engine.physics_ticks_per_second])
	lines.append("Memória: %.0f MB (estática) | vídeo %.0f MB" % [OS.get_static_memory_usage() / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	return "\n".join(lines)

func _build(resp: Dictionary, total: float) -> String:
	var out := PackedStringArray()
	out.append(_header())
	out.append("Duração: %.0f s%s" % [total, " (CANCELADO)" if _cancel else ""])
	out.append("Valores em ms por quadro (média). CPU = scripts medidos + montar o desenho (sem a física do motor); GPU = placa de vídeo.")
	var i := 1
	for r in results:
		out.append("")
		out.append("%d) %s" % [i, r.name])
		out.append("  %.0f FPS · quadro %.1f ms (p95 %.0f, pior %.0f) · >50ms: %d · >100ms: %d" % [r.fps, r.ms, r.p95, r.worst, r.b50, r.b100])
		out.append("  CPU %.1f · GPU %.1f · render(CPU) %.1f · DC %d · tri %dk · res %.0f%%" % [r.cpu, r.gpu, r.rcpu, r.dc, r.tri / 1000, r.res * 100.0])
		out.append("  draw calls: tela %d · sombra %d (tri da sombra %dk)" % [r.get("vdc", 0), r.get("sdc", 0), r.get("stri", 0) / 1000])
		out.append("  carros %d · pessoas %d · policiais %d · nós %d" % [r.cars, r.peds, r.cops, r.nodes])
		out.append("  top: " + r.top)
		out.append("  malhas do LOD médio montadas: %d" % r.get("midb", 0))
		if r.has("load_ms"):
			out.append("  tela de carregamento: %.1f s" % (r.load_ms / 1000.0))
			for st in r.get("stages", []):
				out.append("    · " + st)
		for sp in r.spikes:
			out.append("  PICO %d ms: %s" % [sp[0], sp[1]])
		i += 1
	var gb := -1.0
	for r in results:
		if str(r.name).begins_with("GPU base"):
			gb = r.gpu
	if gb > 0.0:
		out.append("")
		out.append("== CUSTO DE CADA EFEITO NA GPU (base %.1f ms; positivo = quanto o efeito custa) ==" % gb)
		for r in results:
			if str(r.name).begins_with("GPU ") and not str(r.name).begins_with("GPU base"):
				out.append("  %s: GPU %.1f ms → %+.1f ms · DC tela %d / sombra %d" % [str(r.name).substr(4), r.gpu, gb - r.gpu, r.get("vdc", 0), r.get("sdc", 0)])
	var verdict := _verdict()
	if verdict != "":
		out.append("")
		out.append(verdict)
	return "\n".join(out)

func _verdict() -> String:
	var cpu := 0.0
	var gpu := 0.0
	var nn := 0
	for r in results:
		if str(r.name).begins_with("GPU "):
			continue
		cpu += r.cpu
		gpu += r.gpu
		nn += 1
	if nn == 0:
		return ""
	cpu /= nn
	gpu /= nn
	return "Resumo: CPU média %.1f ms · GPU média %.1f ms → gargalo principal: %s" % [cpu, gpu, "CPU (scripts/física)" if cpu > gpu else "GPU (pixels/sombras/efeitos)"]

func _save_file() -> void:
	var f := FileAccess.open("user://relatorio_teste.txt", FileAccess.WRITE)
	if f:
		f.store_string(report)
		f.close()
	# no Android também tenta a pasta Downloads (se o sistema deixar)
	var dl := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if dl != "":
		var f2 := FileAccess.open(dl.path_join("CrazyThiefDude_relatorio.txt"), FileAccess.WRITE)
		if f2:
			f2.store_string(report)
			f2.close()

# ------------------------------------------------------------------ interface
func _make_ui() -> void:
	if _layer:
		_layer.queue_free()
	_layer = CanvasLayer.new()
	_layer.layer = 90
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	_status = Label.new()
	_status.position = Vector2(20, 90)
	_status.add_theme_font_size_override("font_size", 24)
	_status.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 6)
	_layer.add_child(_status)
	var cb := Button.new()
	cb.text = "CANCELAR TESTE"
	cb.add_theme_font_size_override("font_size", 22)
	cb.position = Vector2(20, 160)
	cb.pressed.connect(func(): _cancel = true)
	_layer.add_child(cb)

func _show_report() -> void:
	for ch in _layer.get_children():
		ch.queue_free()
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.88)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(bg)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 24
	vb.offset_right = -24
	vb.offset_top = 16
	vb.offset_bottom = -16
	_layer.add_child(vb)
	var hb := HBoxContainer.new()
	vb.add_child(hb)
	var t := Label.new()
	t.text = "RELATÓRIO PRONTO — toque COPIAR e cole na conversa"
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", Color(0.4, 1, 0.5))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(t)
	var cp := Button.new()
	cp.text = "  COPIAR  "
	cp.add_theme_font_size_override("font_size", 26)
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(report)
		cp.text = "  COPIADO!  ")
	hb.add_child(cp)
	var cl := Button.new()
	cl.text = "  FECHAR  "
	cl.add_theme_font_size_override("font_size", 26)
	cl.pressed.connect(func(): main.ui._to_title())
	hb.add_child(cl)
	var te := TextEdit.new()
	te.text = report
	te.editable = false
	te.size_flags_vertical = Control.SIZE_EXPAND_FILL
	te.add_theme_font_size_override("font_size", 17)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	vb.add_child(te)
	main.get_tree().paused = true
