extends Node
## Lote 41 — teste automático de desempenho (Configurações → TESTE DE DESEMPENHO).
## Roda cenas controladas, sempre no mesmo lugar e com a mesma câmera, mede cada quadro com o
## perfmon (relógio monotônico) e salva um relatório (.txt) e os quadros (.csv).
## Não muda nada do jogo de forma permanente: as cenas de comparação (sombras, resolução) só valem
## durante a medição, e no fim o jogo é recarregado (o save é gravado antes de começar).

var main: Node
var running := false
var cancel := false
var long := false
var scene_secs := 20.0
var settle_secs := 4.0

var results: Array = []        # um dicionário por cena
var header := {}
var report_text := ""
var csv_rows := PackedStringArray()
var saved_paths: Array = []
var app_paused := false        # o app saiu da tela durante a medição

var _saved := {}               # nó → [process_mode, visible]
var _walk := false
var _drive = null
var _drive_v := 11.0
var _layer: CanvasLayer
var _status: Label
var _t0 := 0
var _tl_n := 0               # segundos da linha do tempo antes do teste começar

const SPOT := Vector3(0.0, 0.3, -32.0)
const SPOT_YAW := 0.0
const SPOT_PITCH := -0.15
const BEACH := Vector3(286.0, 3.0, 40.0)
const BEACH_YAW := -PI * 0.5

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -500   # antes do main: o comando de andar chega no mesmo passo

func _notification(what: int) -> void:
	if running and (what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT):
		app_paused = true

# ------------------------------------------------------------------ controle (andar / dirigir)
func _physics_process(dt: float) -> void:
	if not running:
		return
	if _walk:
		main.hud.joy = Vector2(0, -1)
		main.cam_yaw = wrapf(main.cam_yaw + 0.55 * dt, -PI, PI)   # anda em círculo
	if _drive and is_instance_valid(_drive) and main.player.vehicle == _drive:
		var v: float = _drive.linear_velocity.length()
		_drive.throttle = 0.6 if v < _drive_v else 0.0
		_drive.brake_in = 0.0
		_drive.steer_in = 0.0

# ------------------------------------------------------------------ grupos de entidades
func _kind(n: Node) -> String:
	var sc = n.get_script()
	if sc == null:
		return ""
	var f: String = sc.resource_path.get_file()
	match f:
		"car.gd", "arcade.gd", "tank.gd", "jet.gd":
			return "veh"
		"ped.gd", "cop.gd", "humanoid.gd":
			return "ppl"
	return ""

## liga/desliga um grupo inteiro: "veh" (todos os veículos fora o do jogador + IA do trânsito)
## ou "ppl" (pedestres, policiais, gangues, seguranças, soldados, cães, bichos do mar e as IAs deles)
func _set_group(g: String, off: bool) -> void:
	var nodes: Array = []
	if g == "veh":
		nodes.append(main.traffic_sys)
	else:
		for s in ["dogs", "police", "gangs", "incidents", "airport", "armybase", "sea"]:
			nodes.append(main.get(s))
	var picked := {}
	for n in main.find_children("*", "", true, false):
		if _kind(n) != g:
			continue
		if n == main.player or n == main.player.body or n == main.player.vehicle or n == _drive:
			continue
		if main.player.is_ancestor_of(n):
			continue
		if main.player.vehicle and main.player.vehicle.is_ancestor_of(n):
			continue
		if _drive and is_instance_valid(_drive) and _drive.is_ancestor_of(n):
			continue
		# o corpo de um veículo (motorista) vai junto com o veículo
		var p := n.get_parent()
		var inside := false
		while p and p != main:
			if picked.has(p) or _kind(p) == "veh":
				inside = true
				break
			p = p.get_parent()
		if inside:
			continue
		picked[n] = true
		nodes.append(n)
	for n in nodes:
		if n == null or not is_instance_valid(n):
			continue
		if off:
			if not _saved.has(n):
				_saved[n] = [n.process_mode, n.visible if n is Node3D else true]
			n.process_mode = Node.PROCESS_MODE_DISABLED
			if n is Node3D:
				n.visible = false
	if not off:
		for n in _saved.keys():
			if not is_instance_valid(n):
				_saved.erase(n)
				continue
			var k := _kind(n)
			var mine: bool = (g == "veh" and (k == "veh" or n == main.traffic_sys)) or (g == "ppl" and (k == "ppl" or not (k == "veh" or n == main.traffic_sys)))
			if mine:
				n.process_mode = _saved[n][0]
				if n is Node3D:
					n.visible = _saved[n][1]
				_saved.erase(n)

func _restore_all() -> void:
	for n in _saved.keys():
		if is_instance_valid(n):
			n.process_mode = _saved[n][0]
			if n is Node3D:
				n.visible = _saved[n][1]
	_saved.clear()

func _place(pos: Vector3, yaw: float, pitch: float) -> void:
	var pl = main.player
	if pl.vehicle:
		var c = pl.vehicle
		main.vehanim.cancel()
		main.finish_exit(c, c.global_position + c.global_transform.basis.x * 2.5)
	pl.global_position = pos
	pl.velocity = Vector3.ZERO
	main.hud.joy = Vector2.ZERO
	main.cam_yaw = yaw
	main.cam_pitch = pitch

func _counts() -> Dictionary:
	var cars_on := 0
	var cars_tot := 0
	for c in main.cars:
		if is_instance_valid(c):
			cars_tot += 1
			if c.can_process() and c.is_visible_in_tree():
				cars_on += 1
	var ppl_on := 0
	var ppl_tot := 0
	for n in main.find_children("*", "", true, false):
		if _kind(n) == "ppl" and not (n.get_script().resource_path.ends_with("humanoid.gd") and _kind(n.get_parent()) == "ppl"):
			ppl_tot += 1
			if n.can_process() and n.is_visible_in_tree():
				ppl_on += 1
	return {"cars_on": cars_on, "cars": cars_tot, "ppl_on": ppl_on, "ppl": ppl_tot,
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"phys_active": int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		"mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"vmem_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0}

# ------------------------------------------------------------------ espera em tempo REAL
func _wait(secs: float) -> void:
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < end and not cancel:
		await get_tree().process_frame

# ------------------------------------------------------------------ roteiro
func run(long_mode: bool) -> void:
	if running:
		return
	running = true
	cancel = false
	long = long_mode
	scene_secs = 45.0 if long else 20.0
	settle_secs = 6.0 if long else 4.0
	_drive_v = 8.0 if long else 11.0
	if OS.get_environment("DIAGSECS") != "":       # teste no PC: cenas curtas
		scene_secs = float(OS.get_environment("DIAGSECS"))
		settle_secs = 2.0
	results.clear()
	csv_rows = PackedStringArray(["cena,quadro_ms,entrada_ms,fisica_ms,fisica_scripts_ms,passos,logica_ms,pos_ms,render_thread_ms,render_cpu_godot_ms,gpu_godot_ms,draw_calls,objetos,preparo_render_ms"])
	_t0 = Time.get_ticks_msec()
	_tl_n = main.perf.timeline.size()
	main.perf.mark("início do teste de desempenho")
	var ui = main.ui
	ui.save_game()                     # o jogo é recarregado no fim: grava antes
	ui._close()
	get_tree().paused = false
	Engine.time_scale = 1.0
	var prev_god: bool = main.god
	main.diag_hold = true
	main.god = true
	main.hud.input_block = true
	main.wanted = 0
	main.heat = 0.0
	if main.police and main.police.has_method("clear"):
		main.police.clear()
	if main.weather:
		main.weather.set_mode(1)       # céu limpo durante o teste (o seu ajuste volta no fim)
	main.tod = 12.0
	_make_ui()
	main.perf.hide_overlay(true)
	header = _header()
	var sun = main.sun
	var sh0: bool = sun.shadow_enabled if sun else false
	var vp := get_viewport()
	var sc0: float = vp.scaling_3d_scale
	var pm0: int = main.perf.mode

	var scenes := [
		["cenario", "Só o cenário (sem veículos, pessoas e IA) · jogador parado"],
		["andando", "Só o cenário · jogador andando em círculo"],
		["veiculos", "Cenário + veículos e trânsito · parado"],
		["tudo", "Tudo ligado (veículos, pessoas, polícia, IA) · parado"],
		["sombras", ("Tudo ligado · SEM sombras (comparação)" if sh0 else "Tudo ligado · COM sombras (comparação)")],
		["resolucao", "Tudo ligado · resolução 3D %d%% (comparação)" % int(round(_ab_scale(sc0) * 100.0))],
		["relogio", "Tudo ligado · medidor só com relógio (sem medidas do Godot)"],
		["desligado", "Tudo ligado · medidor DESLIGADO (FPS contado pelo motor)"],
		["dirigindo", "Dirigindo na avenida (~%d km/h)" % int(_drive_v * 3.6)],
		["praia", "Praia olhando o mar · tudo ligado"],
		["repeticao", "Tudo ligado · parado (repetição no fim: aquecimento)"],
		["perseguicao", "Perseguição a pé com 3 estrelas (polícia chegando e atirando)"],
	]
	var i := 0
	for sd in scenes:
		if cancel:
			break
		i += 1
		var id: String = sd[0]
		_status_text(i, scenes.size(), sd[1], "preparando")
		# ---- montagem da cena
		_walk = false
		match id:
			"cenario":
				_place(SPOT, SPOT_YAW, SPOT_PITCH)
				_set_group("veh", true)
				_set_group("ppl", true)
			"andando":
				_walk = true
			"veiculos":
				_place(SPOT, SPOT_YAW, SPOT_PITCH)
				_set_group("veh", false)
			"tudo":
				_set_group("ppl", false)
			"sombras":
				if sun:
					sun.shadow_enabled = not sh0
					if sun.shadow_enabled and sun.directional_shadow_max_distance < 1.0:
						sun.directional_shadow_max_distance = 45.0
			"resolucao":
				if sun:
					sun.shadow_enabled = sh0
				vp.scaling_3d_scale = _ab_scale(sc0)
			"relogio":
				vp.scaling_3d_scale = sc0
				main.perf.set_mode(1)
			"desligado":
				main.perf.set_mode(0)
			"dirigindo":
				main.perf.set_mode(pm0)
				_drive = main._spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color(0.7, 0.1, 0.1), false, "sedan")
				main.player.global_position = _drive.global_position
				main.vehanim.cancel()
				main.finish_enter(_drive)
				main.cam_yaw = -PI * 0.5
			"praia":
				_end_drive()
				_place(BEACH, BEACH_YAW, -0.08)
			"repeticao":
				_place(SPOT, SPOT_YAW, SPOT_PITCH)
			"perseguicao":
				main._raise_wanted(6)
				if main.police:
					main.police.knows = true
					main.police.last_known = main.player.global_position
		# ---- aquecimento (troca de cena: compila shaders, carrega coisas) — medido à parte
		_status_text(i, scenes.size(), sd[1], "aquecendo")
		var full: bool = id != "relogio" and id != "desligado"
		var warm := {}
		if id != "desligado":
			main.perf.rec_start(full)
			await _wait(settle_secs)
			warm = main.perf.summarize(main.perf.rec_stop())
		else:
			await _wait(settle_secs)
		if cancel:
			break
		# ---- medição
		app_paused = false
		var r := {"id": id, "name": sd[1], "warm": warm}
		r.t_start = main.perf.temps()
		r.f_start = main.perf.cpu_freqs()
		r.counts = _counts()
		var efps := PackedFloat32Array()
		_status_text(i, scenes.size(), sd[1], "medindo")
		if id != "desligado":
			main.perf.rec_start(full)
		var end := Time.get_ticks_msec() + int(scene_secs * 1000.0)
		var nxt := Time.get_ticks_msec() + 1000
		var frames0 := Engine.get_frames_drawn()
		var tm0 := Time.get_ticks_usec()
		while Time.get_ticks_msec() < end and not cancel:
			await get_tree().process_frame
			if Time.get_ticks_msec() >= nxt:
				nxt += 1000
				efps.append(Engine.get_frames_per_second())
				_status_text(i, scenes.size(), sd[1], "medindo %d s" % int((end - Time.get_ticks_msec()) / 1000.0))
		r.frames_drawn = Engine.get_frames_drawn() - frames0
		r.wall_s = (Time.get_ticks_usec() - tm0) / 1e6
		if id != "desligado":
			var cols: Array = main.perf.rec_stop()
			r.s = main.perf.summarize(cols)
			_csv(id, cols)
		else:
			r.s = {}
		r.engine_fps = efps
		r.t_end = main.perf.temps()
		r.f_end = main.perf.cpu_freqs()
		r.paused = app_paused
		if id == "dirigindo" and _drive and is_instance_valid(_drive):
			r.speed = _drive.linear_velocity.length()
		if id == "perseguicao":
			r.wanted = main.wanted
			r.cops = main.police.cops.size() if main.police else 0
		results.append(r)
	# ---- fim: tudo de volta
	_walk = false
	main.hud.joy = Vector2.ZERO
	if sun:
		sun.shadow_enabled = sh0
	vp.scaling_3d_scale = sc0
	main.perf.set_mode(pm0)
	_end_drive()
	_restore_all()
	main.god = prev_god
	report_text = build_report()
	_save()
	running = false
	main.perf.hide_overlay(false)
	if _layer:
		_layer.queue_free()
		_layer = null
	main.diag_hold = false
	main.hud.input_block = false
	if main.shot != "":
		print(report_text)
		print("DIAGFILES ", saved_paths)
		ui.show_diag_report(report_text, saved_paths, true)
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(main.shot)
		get_tree().quit()
		return
	ui.show_diag_report(report_text, saved_paths, true)

func _ab_scale(sc0: float) -> float:
	return 0.5 if sc0 > 0.55 else 0.35

func _end_drive() -> void:
	if _drive and is_instance_valid(_drive):
		if main.player.vehicle == _drive:
			main.vehanim.cancel()
			main.finish_exit(_drive, _drive.global_position + _drive.global_transform.basis.x * 2.5)
		main.cars.erase(_drive)
		_drive.queue_free()
	_drive = null

# ------------------------------------------------------------------ tela de andamento
func _make_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 96
	add_child(_layer)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.08, 0.78)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(8)
	sb.border_color = Color(1, 0.8, 0.2, 0.9)
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_preset(Control.PRESET_CENTER_TOP)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.position.y = 6
	_layer.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	p.add_child(row)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", Color(1, 0.95, 0.75))
	row.add_child(_status)
	var b := Button.new()
	b.text = "CANCELAR"
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(func(): cancel = true)
	row.add_child(b)

func _status_text(i: int, n: int, name: String, st: String) -> void:
	if _status:
		var el := (Time.get_ticks_msec() - _t0) / 1000
		_status.text = "TESTE DE DESEMPENHO · não toque na tela · cena %d/%d · %s\n%s · %d:%02d" % [i, n, st, name, el / 60, el % 60]

# ------------------------------------------------------------------ informações do aparelho
func _header() -> Dictionary:
	var h := {}
	var vi := Engine.get_version_info()
	h.godot = vi.get("string", "?")
	var rm: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile" if OS.has_feature("mobile") else "rendering/renderer/rendering_method", "?"))
	var api := RenderingServer.get_video_adapter_api_version()
	# sem RenderingDevice = renderizador de Compatibilidade (OpenGL); com ele = Vulkan (Mobile/Forward+)
	var real := ("Vulkan · %s" % rm) if RenderingServer.get_rendering_device() != null else "Compatibilidade (OpenGL/OpenGL ES) — o Vulkan NÃO está sendo usado"
	h.renderer = "configurado: %s · em uso: %s" % [rm, real]
	h.gpu = "%s · %s · API %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), api]
	h.device = "%s · %s %s · CPU %s · %d núcleos" % [OS.get_model_name(), OS.get_name(), OS.get_version(), OS.get_processor_name(), OS.get_processor_count()]
	var mi := OS.get_memory_info()
	h.memory = "RAM física %s · livre %s · disponível %s" % [_mb(mi.get("physical", -1)), _mb(mi.get("free", -1)), _mb(mi.get("available", -1))]
	var vp := get_viewport()
	h.display = "tela %s · %s Hz · janela %s · viewport %s · 3D renderizado a %d%% (%s)" % [
		str(DisplayServer.screen_get_size()), (str(snappedf(DisplayServer.screen_get_refresh_rate(), 0.1)) if DisplayServer.screen_get_refresh_rate() > 1.0 else "indisponível"),
		str(DisplayServer.window_get_size()), str(vp.get_visible_rect().size), int(round(vp.scaling_3d_scale * 100.0)),
		str(Vector2i(vp.get_visible_rect().size * vp.scaling_3d_scale))]
	h.aa = "MSAA 3D %s · AA de tela %s" % [["desligado", "2×", "4×", "8×"][clampi(vp.msaa_3d, 0, 3)], ["desligado", "FXAA"][clampi(vp.screen_space_aa, 0, 1)]]
	var vs: String = ["desligado", "ligado", "adaptativo", "mailbox"][clampi(DisplayServer.window_get_vsync_mode(), 0, 3)]
	h.engine = "física %d Hz · máx. %d passos por quadro · vsync %s · limite de FPS %s · modelo de threads %s" % [
		Engine.physics_ticks_per_second, Engine.max_physics_steps_per_frame, vs,
		("sem limite" if Engine.max_fps == 0 else str(Engine.max_fps)),
		["inseguro", "seguro (render na thread principal)", "multi-thread"][clampi(int(ProjectSettings.get_setting("rendering/driver/threads/thread_model", 1)), 0, 2)]]
	var s: Dictionary = main.ui.settings
	h.settings = "Qualidade %s · Renderização %s · População %s · Clima %s · Câmera %s · Contador %s" % [
		["Baixa", "Média", "Alta"][clampi(int(s.get("quality", 1)), 0, 2)],
		["Baixa", "Média", "Alta"][clampi(int(s.get("render", 1)), 0, 2)],
		["Muito baixa", "Baixa", "Média", "Alta"][clampi(int(s.get("pop", 2)), 0, 3)],
		["Automático", "Sempre limpo", "Sempre chuva", "Tempestade"][clampi(int(s.get("weather", 0)), 0, 3)],
		["Perto", "Média", "Longe"][clampi(int(s.get("cam", 1)), 0, 2)],
		["Desligado", "Simples", "Completo"][clampi(int(s.get("fps", 1)), 0, 2)]]
	var sun = main.sun
	var env = main.world_env
	h.graphics = "sombras %s (até %s m) · glow %s · neblina %s · distância da câmera %s m" % [
		("ligadas" if sun and sun.shadow_enabled else "desligadas"), str(sun.directional_shadow_max_distance if sun else 0),
		("ligado" if env and env.glow_enabled else "desligado"), (str(snappedf(env.fog_density, 0.0001)) if env else "?"),
		str(main.cam.far if main.cam else 0)]
	h.temps = main.perf.temps()
	h.freqs = main.perf.cpu_freqs()
	h.date = Time.get_datetime_string_from_system(false, true)
	h.build = main.build_id
	return h

static func _mb(v) -> String:
	if int(v) < 0:
		return "indisponível"
	return "%d MB" % int(int(v) / 1048576)

# ------------------------------------------------------------------ relatório
static func f1(v: float) -> String:
	return ("%.1f" % v).replace(".", ",")

static func _wait_txt(w: float) -> String:
	if w < 0.0:
		return "≈0 ms (diferença negativa de %s ms entre as duas medidas = imprecisão)" % f1(-w)
	return "%s ms" % f1(w)

static func _tmax(d: Dictionary) -> String:
	if d.is_empty():
		return "indisponível"
	var best := ""
	var bv := -999.0
	for k in d:
		if float(d[k]) > bv:
			bv = float(d[k])
			best = k
	return "%s °C (%s)" % [f1(bv), best]

static func _freqs(a: Array) -> String:
	if a.is_empty() or a.all(func(x): return int(x) < 0):
		return "indisponível"
	return " ".join(a.map(func(x): return "?" if int(x) < 0 else str(x)))

func _csv(id: String, cols: Array) -> void:
	var n: int = cols[0].size()
	for k in n:
		var row := PackedStringArray([id])
		for i in main.perf.NF:
			var v: float = cols[i][k]
			row.append(("%.0f" % v) if i == 4 or i == 10 or i == 11 else ("%.3f" % v))
		csv_rows.append(",".join(row))

func _res(id: String) -> Dictionary:
	for r in results:
		if r.id == id:
			return r
	return {}

func _efps(r: Dictionary) -> float:
	var a: PackedFloat32Array = r.get("engine_fps", PackedFloat32Array())
	if a.is_empty():
		return -1.0
	var t := 0.0
	for v in a:
		t += v
	return t / a.size()

func build_report() -> String:
	var L := PackedStringArray()
	var h := header
	L.append("RELATÓRIO DE DESEMPENHO — Crazy Thief Dude (Godot)")
	L.append("Data: %s · build b%s · teste %s (%d s por cena + %d s de aquecimento)%s" % [h.date, h.build, ("LONGO" if long else "normal"), int(scene_secs), int(settle_secs), (" · CANCELADO no meio" if cancel else "")])
	L.append("")
	L.append("== APARELHO E CONFIGURAÇÃO ==")
	L.append("Godot: " + h.godot)
	L.append("Renderizador: " + h.renderer)
	L.append("GPU: " + h.gpu)
	L.append("Aparelho: " + h.device)
	L.append("Memória: " + h.memory)
	L.append("Tela: " + h.display)
	L.append("Antisserrilhado: " + h.aa)
	L.append("Motor: " + h.engine)
	L.append("Configurações do jogo: " + h.settings)
	L.append("Gráficos em uso: " + h.graphics)
	L.append("Temperatura no início: " + _tmax(h.temps) + ("" if h.temps.is_empty() else " · todas: " + str(h.temps)))
	L.append("Frequência dos núcleos no início (MHz): " + _freqs(h.freqs))
	var gpu_any := false
	for r in results:
		if int(r.get("s", {}).get("gpu_pos", 0)) > 0:
			gpu_any = true
	L.append("Tempo de GPU: " + ("MEDIDO pelo Godot (consultas de tempo da GPU)" if gpu_any else "NÃO MEDIDO — o driver devolveu 0 em todos os quadros; a coluna GPU fica vazia e nada foi estimado no lugar"))
	L.append("")
	L.append("== COMO LER ==")
	L.append("quadro = tempo real entre dois quadros (relógio monotônico do sistema, não o delta do jogo).")
	L.append("física = passos de física do quadro (scripts _physics_process + motor de física); lógica = _process de todos os nós;")
	L.append("pós = chamadas adiadas e nós apagados; render = bloco do render na thread principal (montar e enviar + esperar o driver/vsync).")
	L.append("CPU render = medido pelo Godot; espera = render − CPU render (diferença de duas medidas: inclui vsync e a GPU segurando a fila).")
	L.append("ritmo = tempo de jogo simulado ÷ tempo real (100% = normal; abaixo disso o jogo fica em câmera lenta).")
	L.append("travadas = quadros > 50 ms e > 2,5× a mediana. FPS do motor = Engine.get_frames_per_second (contagem do próprio Godot por segundo).")
	L.append("")
	L.append("== CENAS ==")
	for r in results:
		var s: Dictionary = r.get("s", {})
		L.append("")
		L.append("[%s] %s%s" % [r.id, r.name, ("  ⚠ o app saiu da tela durante a medição: números inválidos" if r.get("paused", false) else "")])
		if s.is_empty() or int(s.get("n", 0)) == 0:
			L.append("  FPS (contado pelo motor, medidor desligado): média %s · quadros desenhados %d em %s s = %s FPS" % [f1(_efps(r)), r.frames_drawn, f1(r.wall_s), f1(r.frames_drawn / maxf(r.wall_s, 0.001))])
		else:
			L.append("  FPS real %s (motor: %s) · quadro média %s ms · mediana %s · P95 %s · P99 %s · máx %s · desvio %s" % [f1(s.fps), f1(_efps(r)), f1(s.avg), f1(s.p50), f1(s.p95), f1(s.p99), f1(s.max), f1(s.sd)])
			L.append("  travadas %d (limite %s ms) · >100 ms: %d · >250 ms: %d · ritmo do jogo %d%% · %d quadros" % [s.stutter, f1(s.stutter_lim), s.over100, s.over250, int(round(s.rhythm * 100.0)), s.n])
			L.append("  física %s ms (%s passos/quadro: scripts %s + motor %s) · lógica %s · pós %s · entrada/sistema %s · render %s" % [f1(s.phys), f1(s.steps), f1(s.phys_sc), f1(s.phys_eng), f1(s.proc), f1(s.post), f1(s.pre), f1(s.rend)])
			if s.get("rcpu", -1.0) >= 0.0:
				var g := ("GPU %s ms" % f1(s.gpu)) if int(s.get("gpu_pos", 0)) > 0 else "GPU não medida (0 do driver)"
				if int(s.get("gpu_pos", 0)) > 0 and s.gpu > s.avg * 1.5:
					g += " (SUSPEITO: maior que o quadro)"
				L.append("  CPU do render %s ms · espera driver/vsync %s · %s · draw calls %d · objetos %d" % [f1(s.rcpu), _wait_txt(s.get("wait", 0.0)), g, int(s.dc), int(s.obj)])
			else:
				L.append("  (sem medidas do Godot nesta cena: o medidor estava só com relógio)")
		var w: Dictionary = r.get("warm", {})
		if int(w.get("n", 0)) > 0:
			L.append("  aquecimento (troca de cena): pior quadro %s ms · travadas %d · >250 ms: %d" % [f1(w.max), w.stutter, w.over250])
		var c: Dictionary = r.counts
		L.append("  em cena: veículos ativos %d/%d · pessoas ativas %d/%d · nós %d · corpos de física ativos %d · RAM do jogo %s MB · vídeo %s MB" % [c.cars_on, c.cars, c.ppl_on, c.ppl, c.nodes, c.phys_active, f1(c.mem_mb), f1(c.vmem_mb)])
		L.append("  temperatura: início %s · fim %s · núcleos no fim (MHz): %s" % [_tmax(r.t_start), _tmax(r.t_end), _freqs(r.f_end)])
		if r.has("speed"):
			L.append("  velocidade do carro no fim: %d km/h" % int(r.speed * 3.6))
		if r.has("wanted"):
			L.append("  estrelas no fim: %d · policiais a pé: %d" % [r.wanted, r.cops])
	L.append("")
	L.append("== DIFERENÇAS MEDIDAS (média do quadro, ms) ==")
	var pairs := [["andando", "cenario", "Andar (vs. parado só no cenário)"],
		["veiculos", "cenario", "Veículos + trânsito (vs. só cenário)"],
		["tudo", "veiculos", "Pessoas + polícia + IA (vs. cenário + veículos)"],
		["tudo", "cenario", "Tudo (vs. só cenário)"],
		["sombras", "tudo", "Comparação de sombras"],
		["resolucao", "tudo", "Comparação de resolução 3D"],
		["tudo", "relogio", "Custo do medidor completo (vs. só relógio)"],
		["dirigindo", "tudo", "Dirigindo (vs. tudo parado)"],
		["praia", "tudo", "Praia (vs. tudo parado na cidade)"],
		["repeticao", "tudo", "Repetição no fim (aquecimento do aparelho)"],
		["perseguicao", "tudo", "Perseguição 3★ (vs. tudo parado)"]]
	for pr in pairs:
		var a := _res(pr[0])
		var b := _res(pr[1])
		var sa: Dictionary = a.get("s", {})
		var sb: Dictionary = b.get("s", {})
		if sa.is_empty() or sb.is_empty() or int(sa.get("n", 0)) == 0 or int(sb.get("n", 0)) == 0:
			continue
		var line := "%s: quadro %s → %s (%s%s) · FPS %s → %s · física %s → %s · lógica %s → %s · render %s → %s" % [pr[2],
			f1(sb.avg), f1(sa.avg), ("+" if sa.avg >= sb.avg else ""), f1(sa.avg - sb.avg), f1(sb.fps), f1(sa.fps),
			f1(sb.phys), f1(sa.phys), f1(sb.proc), f1(sa.proc), f1(sb.rend), f1(sa.rend)]
		if sa.get("dc", -1.0) >= 0.0 and sb.get("dc", -1.0) >= 0.0:
			line += " · draw calls %d → %d" % [int(sb.dc), int(sa.dc)]
		L.append(line)
	var rr := _res("relogio")
	var rd := _res("desligado")
	if not rr.is_empty() and not rd.is_empty() and not rr.get("s", {}).is_empty():
		L.append("Medidor só relógio × desligado: FPS do motor %s (relógio) × %s (desligado)" % [f1(_efps(rr)), f1(_efps(rd))])
	L.append("")
	L.append("== ONDE VAI O TEMPO NA CENA \"TUDO LIGADO\" (medido) ==")
	var t := _res("tudo")
	var st: Dictionary = t.get("s", {})
	if not st.is_empty() and int(st.get("n", 0)) > 0:
		var parts := [["física", st.phys], ["lógica (_process)", st.proc], ["render na thread principal", st.rend], ["pós (adiados/exclusões)", st.post], ["entrada/sistema", st.pre]]
		parts.sort_custom(func(x, y): return x[1] > y[1])
		for p in parts:
			L.append("  %s: %s ms (%d%% do quadro)" % [p[0], f1(p[1]), int(round(100.0 * p[1] / maxf(st.avg, 0.001)))])
		if st.get("rcpu", -1.0) >= 0.0:
			L.append("  dentro do render: CPU do render %s ms · espera driver/vsync %s%s" % [f1(st.rcpu), _wait_txt(st.get("wait", 0.0)), (" · GPU %s ms" % f1(st.gpu)) if int(st.get("gpu_pos", 0)) > 0 else " · GPU não medida"])
		L.append("  dentro da física: scripts %s ms · motor de física %s ms · %s passos por quadro" % [f1(st.phys_sc), f1(st.phys_eng), f1(st.steps)])
	L.append("")
	L.append_array(loading_lines(_tl_n))
	L.append("")
	L.append("Arquivo com todos os quadros (.csv): colunas " + csv_rows[0])
	return "\n".join(L)

## abertura do jogo: etapas (com quanto cada uma levou), segundos sem nenhum quadro e quadros longos
func loading_lines(n_sec: int) -> PackedStringArray:
	var L := PackedStringArray()
	L.append("== ABERTURA DO JOGO (relógio real; cada número = quadros terminados naquele segundo) ==")
	var ev: Array = main.perf.events
	L.append("(\"pronto: X\" = a etapa X terminou; o número entre parênteses é quanto tempo passou desde o evento anterior = duração da etapa)")
	for i in ev.size():
		var prv: float = ev[i - 1][0] if i > 0 else 0.0
		L.append("  %s s · %s  (+%s s)" % [f1(ev[i][0]), ev[i][1], f1(ev[i][0] - prv)])
	var tl: PackedFloat32Array = main.perf.timeline
	var n := mini(n_sec, tl.size())
	var zero := 0
	var low := 0
	var line := PackedStringArray()
	for k in mini(n, 900):
		line.append(str(int(tl[k])))
		if tl[k] < 0.5:
			zero += 1
		elif tl[k] < 10.0:
			low += 1
	L.append("Segundos sem NENHUM quadro: %d · segundos com 1–9 quadros: %d · total medido: %d s" % [zero, low, n])
	var lf: Array = main.perf.long_frames
	if not lf.is_empty():
		L.append("Quadros acima de 1 s (início → duração): " + " · ".join(lf.slice(0, 30).map(func(e): return "%s s → %s s" % [f1(e[0]), f1(e[1])])))
	L.append("Quadros por segundo, do app abrir até o teste: " + " ".join(line))
	return L

func _save() -> void:
	saved_paths.clear()
	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "_")
	var dirs := ["user://diagnostico"]
	if OS.get_name() == "Android":
		# pasta externa do próprio app (não pede permissão; aparece em Android/data/<app>/files no gerenciador de arquivos)
		var parts := OS.get_user_data_dir().split("/")     # /data/user/0/<pacote>/files
		var pk := ""
		for j in parts.size() - 1:
			if parts[j + 1] == "files":
				pk = parts[j]
		if pk != "":
			dirs.append("/storage/emulated/0/Android/data/%s/files/diagnostico" % pk)
	var dl := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if dl != "":
		dirs.append(dl.path_join("CrazyThiefDude"))
	for d in dirs:
		DirAccess.make_dir_recursive_absolute(d)
		var ok := true
		for ext in ["txt", "csv"]:
			var p: String = d.path_join("desempenho_%s.%s" % [stamp, ext])
			var f := FileAccess.open(p, FileAccess.WRITE)
			if f == null:
				ok = false
				continue
			f.store_string(report_text if ext == "txt" else "\n".join(csv_rows))
			f.close()
			saved_paths.append(ProjectSettings.globalize_path(p) if p.begins_with("user://") else p)
		if not ok and d != "user://diagnostico":
			saved_paths.append("(não foi possível gravar em %s: o Android bloqueou a pasta)" % d)
	var f2 := FileAccess.open("user://diagnostico/ultimo.txt", FileAccess.WRITE)
	if f2:
		f2.store_string(report_text)
		f2.close()
