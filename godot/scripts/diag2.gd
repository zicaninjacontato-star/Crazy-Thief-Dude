extends "res://scripts/diag.gd"
## Lote 41b — 2ª etapa do diagnóstico (só medição; nada do jogo muda de forma permanente).
##  • TESTE DE EFEITOS (GPU): no mesmo lugar, com tudo ligado, desliga UM recurso por vez e compara
##    com a base medida logo antes e logo depois (sequência B, F1, B, F2, …, B repetida em rodadas).
##    Tudo no modo Simples (só relógio). No fim, uma janela curta no modo Completo por configuração
##    lê o tempo de GPU (essa janela tem a interferência do medidor e é mostrada à parte).
##  • TESTE DE SCRIPTS (CPU): 3 cenas; em cada uma, janelas alternadas sem perfil / com perfil
##    (cpuprof.gd). As janelas sem perfil dão as fases sem interferência; a diferença entre elas dá o
##    custo do perfil; uma janela no modo Completo separa a CPU do render da espera pela GPU.

var prof: Node
var gpu_res: Array = []        # por recurso: {id, name, deltas, base, var, full_base, full_var, ...}
var gpu_base_full := {}
var cpu_res: Array = []        # por cena
var cal_us := 0.0
var test_kind := ""
var _sv := {}                  # estado guardado pelo _begin
var resp: Array = []           # teste de renascer: um dicionário por rodada
var _rs_on := false
var _rs_samples: Array = []    # [usec, corpos ativos, pares de contato, nós]
var bench: Array = []          # teste de carregamento: [nome, total ms, itens, ms nos 3 quadros seguintes]

func _ready() -> void:
	super._ready()
	prof = load("res://scripts/cpuprof.gd").new()
	prof.main = main
	add_child(prof)

# ------------------------------------------------------------------ início / fim comuns
func _begin(kind: String, long_mode: bool) -> void:
	running = true
	cancel = false
	long = long_mode
	test_kind = kind
	results.clear()
	gpu_res.clear()
	cpu_res.clear()
	gpu_base_full = {}
	csv_rows = PackedStringArray(["janela,quadro_ms,entrada_ms,fisica_ms,fisica_scripts_ms,passos,logica_ms,pos_ms,render_thread_ms,render_cpu_godot_ms,gpu_godot_ms,draw_calls,objetos,preparo_render_ms"])
	_t0 = Time.get_ticks_msec()
	_tl_n = main.perf.timeline.size()
	main.perf.mark("início do teste: " + kind)
	var ui = main.ui
	ui.save_game()
	ui._close()
	get_tree().paused = false
	Engine.time_scale = 1.0
	_sv = {"god": main.god, "pm": main.perf.mode, "sh": main.sun.shadow_enabled if main.sun else false, "sc": get_viewport().scaling_3d_scale}
	main.diag_hold = true
	main.god = true
	main.hud.input_block = true
	main.wanted = 0
	main.heat = 0.0
	if main.police and main.police.has_method("clear"):
		main.police.clear()
	if main.weather:
		main.weather.set_mode(1)
	main.tod = 12.0
	_make_ui()
	main.perf.hide_overlay(true)
	main.perf.set_mode(1)                 # Simples durante todo o teste (pedido: menos interferência)
	header = _header()
	prof.exclude = [main.perf, self, prof] + main.perf.get_children()

func _finish() -> void:
	_walk = false
	main.hud.joy = Vector2.ZERO
	if prof.on:
		prof.stop()
	if main.sun:
		main.sun.shadow_enabled = _sv.sh
	get_viewport().scaling_3d_scale = _sv.sc
	_end_drive()
	_restore_all()
	main.god = _sv.god
	main.perf.set_mode(_sv.pm)
	report_text = build_report2()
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
		main.ui.show_diag_report(report_text, saved_paths, true)
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(main.shot)
		get_tree().quit()
		return
	main.ui.show_diag_report(report_text, saved_paths, true)

## janela de medição: espera `settle` (troca de estado), grava `secs` e devolve as colunas e o resumo
func _window(label: String, secs: float, settle: float, full := false) -> Dictionary:
	var warm := {}
	if settle > 0.0:
		main.perf.rec_start(false)
		await _wait(settle)
		warm = main.perf.summarize(main.perf.rec_stop())
	main.perf.rec_start(full)
	await _wait(secs)
	var cols: Array = main.perf.rec_stop()
	_csv(label, cols)
	return {"cols": cols, "s": main.perf.summarize(cols), "warm": warm}

static func _cat(list: Array) -> Array:
	var out: Array = []
	for i in 13:
		out.append(PackedFloat32Array())
	for cols in list:
		for i in 13:
			out[i].append_array(cols[i])
	return out

# ------------------------------------------------------------------ recursos gráficos (um por vez)
var _tri_mats: Array = []
var _mm_nodes: Array = []
func _features() -> Array:
	var env: Environment = main.world_env
	var sun = main.sun
	var vp := get_viewport()
	var hud = main.hud
	var F: Array = []
	F.append({"id": "sombras", "name": "Sombras do sol", "ok": sun != null and sun.shadow_enabled,
		"fn": func(v: bool): sun.shadow_enabled = not v})
	F.append({"id": "glow", "name": "Glow (brilho)", "ok": env != null and env.glow_enabled,
		"fn": func(v: bool): env.glow_enabled = not v})
	F.append({"id": "neblina", "name": "Neblina (e perspectiva aérea)", "ok": env != null and env.fog_enabled,
		"fn": func(v: bool): env.fog_enabled = not v})
	var aa0: int = vp.screen_space_aa
	F.append({"id": "fxaa", "name": "FXAA (antisserrilhado)", "ok": aa0 != Viewport.SCREEN_SPACE_AA_DISABLED,
		"fn": func(v: bool): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if v else aa0})
	F.append({"id": "ajuste", "name": "Ajuste de cor (contraste/saturação)", "ok": env != null and env.adjustment_enabled,
		"fn": func(v: bool): env.adjustment_enabled = not v})
	var bg0: int = env.background_mode if env else 0
	F.append({"id": "ceu", "name": "Céu desenhado (troca por cor lisa; a luz do céu continua)", "ok": env != null and bg0 == Environment.BG_SKY,
		"fn": func(v: bool):
			if v:
				env.background_color = Color(0.62, 0.72, 0.84)
				env.background_mode = Environment.BG_COLOR
			else:
				env.background_mode = bg0})
	F.append({"id": "iluminacao", "name": "Iluminação dos materiais (modo sem luz; inclui sombras)", "ok": true,
		"fn": func(v: bool): vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED if v else Viewport.DEBUG_DRAW_DISABLED})
	_tri_mats = _triplanar_mats()
	F.append({"id": "triplanar", "name": "Texturas triplanares (%d materiais: fachadas, chão…)" % _tri_mats.size(), "ok": _tri_mats.size() > 0,
		"fn": func(v: bool):
			for m in _tri_mats:
				if is_instance_valid(m): m.uv1_triplanar = not v})
	var water = main.world2.get("water") if main.world2 else null
	F.append({"id": "agua", "name": "Água do mar (malha)", "ok": water != null and is_instance_valid(water) and water.visible,
		"fn": func(v: bool): water.visible = not v})
	_mm_nodes = []
	for n in main.find_children("*", "MultiMeshInstance3D", true, false):
		if n.visible and n.is_visible_in_tree():
			_mm_nodes.append(n)
	F.append({"id": "multimesh", "name": "Árvores, postes e semáforos (%d MultiMesh)" % _mm_nodes.size(), "ok": _mm_nodes.size() > 0,
		"fn": func(v: bool):
			for n in _mm_nodes:
				if is_instance_valid(n): n.visible = not v})
	F.append({"id": "minimapa", "name": "Minimapa (desenho e atualização)", "ok": hud.mm_group != null,
		"fn": func(v: bool):
			hud.mm_off = v
			hud.mm_group.visible = not v})
	F.append({"id": "hud", "name": "HUD inteiro (botões, textos e minimapa)", "ok": true,
		"fn": func(v: bool):
			hud.visible = not v
			hud.mm_off = v})
	var sc0: float = vp.scaling_3d_scale
	var sc1: float = 0.5 if sc0 > 0.55 else snappedf(sc0 * 0.7, 0.01)
	F.append({"id": "resolucao", "name": "Resolução 3D %d%% → %d%% (referência)" % [int(round(sc0 * 100)), int(round(sc1 * 100))], "ok": true,
		"fn": func(v: bool): vp.scaling_3d_scale = sc1 if v else sc0})
	return F.filter(func(f): return f.ok)

func _triplanar_mats() -> Array:
	var seen := {}
	var out: Array = []
	var add := func(m):
		if m is BaseMaterial3D and m.uv1_triplanar and not seen.has(m.get_instance_id()):
			seen[m.get_instance_id()] = true
			out.append(m)
	for n in main.find_children("*", "GeometryInstance3D", true, false):
		if n.material_override:
			add.call(n.material_override)
		var mesh: Mesh = null
		if n is MeshInstance3D:
			mesh = n.mesh
			if mesh:
				for i in mesh.get_surface_count():
					add.call(n.get_surface_override_material(i))
		elif n is MultiMeshInstance3D and n.multimesh:
			mesh = n.multimesh.mesh
		if mesh:
			for i in mesh.get_surface_count():
				add.call(mesh.surface_get_material(i))
	return out

func run_gpu(long_mode: bool) -> void:
	if running:
		return
	_begin("efeitos gráficos (GPU)", long_mode)
	var rounds := 3 if long_mode else 2
	var W := 15.0 if long_mode else 8.0
	var S := 3.0
	if OS.get_environment("DIAGSECS") != "":
		W = float(OS.get_environment("DIAGSECS"))
		S = 1.5
		rounds = int(OS.get_environment("DIAGROUNDS")) if OS.get_environment("DIAGROUNDS") != "" else 2
	_place(SPOT, SPOT_YAW, SPOT_PITCH)
	var feats := _features()
	if OS.get_environment("DIAGFEATS") != "":
		var only := OS.get_environment("DIAGFEATS").split(",")
		feats = feats.filter(func(f): return only.has(f.id))
	for f in feats:
		gpu_res.append({"id": f.id, "name": f.name, "deltas": [], "dphys": [], "dproc": [], "drend": [], "vcols": [], "bcols": [], "warm": 0.0})
	var base_all: Array = []
	var total := rounds * (feats.size() * 2 + 1)
	var k := 0
	_status_text(1, total, "aquecendo (base)", "preparando")
	await _wait(5.0)
	for r in rounds:
		if cancel: break
		k += 1
		_status_text(k, total, "BASE (tudo ligado) · rodada %d/%d" % [r + 1, rounds], "medindo")
		var prev: Dictionary = await _window("base_r%d" % r, W, S)
		base_all.append(prev.cols)
		for i in feats.size():
			if cancel: break
			var f: Dictionary = feats[i]
			k += 1
			_status_text(k, total, "SEM %s · rodada %d/%d" % [f.name, r + 1, rounds], "medindo")
			f.fn.call(true)
			var w: Dictionary = await _window("%s_r%d" % [f.id, r], W, S)
			f.fn.call(false)
			k += 1
			_status_text(k, total, "BASE (tudo ligado) · rodada %d/%d" % [r + 1, rounds], "medindo")
			var nxt: Dictionary = await _window("base_r%d_%d" % [r, i], W, S)
			base_all.append(nxt.cols)
			var g: Dictionary = gpu_res[i]
			var bavg: float = (prev.s.avg + nxt.s.avg) * 0.5
			g.deltas.append(w.s.avg - bavg)
			g.dphys.append(w.s.phys - (prev.s.phys + nxt.s.phys) * 0.5)
			g.dproc.append(w.s.proc - (prev.s.proc + nxt.s.proc) * 0.5)
			g.drend.append(w.s.rend - (prev.s.rend + nxt.s.rend) * 0.5)
			g.vcols.append(w.cols)
			g.bcols.append(prev.cols)
			g.bcols.append(nxt.cols)
			g.warm = maxf(g.warm, w.warm.get("max", 0.0))
			prev = nxt
	# complemento: GPU medida pelo Godot (modo Completo, janelas curtas, com interferência do medidor);
	# cada efeito é comparado com uma base medida logo antes dele
	if not cancel:
		var fulls: Array = []
		for i in feats.size():
			if cancel: break
			var f: Dictionary = feats[i]
			_status_text(total, total, "GPU medida (modo completo) · base para %s" % f.name, "medindo")
			var fb: Dictionary = (await _window("full_base_" + f.id, 4.0, 1.5, true)).s
			fulls.append(fb)
			gpu_res[i].full_base = fb
			_status_text(total, total, "GPU medida (modo completo) · sem %s" % f.name, "medindo")
			f.fn.call(true)
			gpu_res[i].full = (await _window("full_" + f.id, 4.0, 2.0, true)).s
			f.fn.call(false)
		if not fulls.is_empty():
			gpu_base_full = fulls[0]
	results = [{"base": _cat(base_all)}]
	_finish()

# ------------------------------------------------------------------ scripts (CPU)
func run_cpu(long_mode: bool) -> void:
	if running:
		return
	_begin("scripts (CPU)", long_mode)
	var pairs := 3 if long_mode else 2
	var W := 15.0 if long_mode else 10.0
	if OS.get_environment("DIAGSECS") != "":
		W = float(OS.get_environment("DIAGSECS"))
	_drive_v = 8.0
	cal_us = prof.calibrate()
	var scenes := [["tudo", "Tudo ligado · parado"], ["dirigindo", "Dirigindo na avenida (~29 km/h)"], ["perseguicao", "Perseguição a pé com 3 estrelas"]]
	var si := 0
	for sd in scenes:
		if cancel: break
		si += 1
		var id: String = sd[0]
		match id:
			"tudo":
				_place(SPOT, SPOT_YAW, SPOT_PITCH)
			"dirigindo":
				_drive = main._spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color(0.7, 0.1, 0.1), false, "sedan")
				main.player.global_position = _drive.global_position
				main.vehanim.cancel()
				main.finish_enter(_drive)
				main.cam_yaw = -PI * 0.5
			"perseguicao":
				_end_drive()
				_place(SPOT, SPOT_YAW, SPOT_PITCH)
				main._raise_wanted(6)
				if main.police:
					main.police.knows = true
					main.police.last_known = main.player.global_position
		_status_text(si, scenes.size(), sd[1], "aquecendo")
		await _wait(6.0 if long_mode else 4.0)
		var off_l: Array = []
		var on_l: Array = []
		for p in pairs:
			if cancel: break
			_loop_drive()
			_status_text(si, scenes.size(), sd[1], "sem perfil %d/%d" % [p + 1, pairs])
			off_l.append((await _window("%s_sem_perfil_%d" % [id, p], W, 1.0)).cols)
			_loop_drive()
			_status_text(si, scenes.size(), sd[1], "com perfil %d/%d" % [p + 1, pairs])
			prof.start(p == 0)
			await _wait(0.5)                    # 1ª recoleta já feita; deixa assentar
			on_l.append((await _window("%s_com_perfil_%d" % [id, p], W, 0.0)).cols)
			prof.stop()
		if cancel: break
		_loop_drive()
		_status_text(si, scenes.size(), sd[1], "render × GPU (modo completo)")
		var full: Dictionary = (await _window("%s_completo" % id, 6.0, 1.5, true)).s
		cpu_res.append({"id": id, "name": sd[1], "off": main.perf.summarize(_cat(off_l)), "on": main.perf.summarize(_cat(on_l)),
			"full": full, "table": prof.table(), "main": prof.main_sections(), "frames": prof.frames, "steps": prof.steps,
			"released": prof.released, "speed": (_drive.linear_velocity.length() if _drive and is_instance_valid(_drive) else -1.0),
			"wanted": main.wanted, "counts": _counts()})
	_finish()

## dirigindo: volta o carro ao começo da avenida entre as janelas (fora da medição)
func _loop_drive() -> void:
	if _drive and is_instance_valid(_drive) and _drive.global_position.x > 120.0:
		var t: Transform3D = _drive.global_transform
		t.origin = Vector3(-230.0, 0.8, -332.6)
		_drive.global_transform = t

# ------------------------------------------------------------------ relatório
static func _mean(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v in a:
		t += v
	return t / a.size()

static func _sgn(v: float) -> String:
	return ("+" if v >= 0.0 else "") + f1(v)

func build_report2() -> String:
	var L := PackedStringArray()
	var h := header
	L.append("RELATÓRIO DE DESEMPENHO (2ª etapa) — %s" % test_kind)
	L.append("Data: %s · build b%s · teste %s%s · medidor no modo SIMPLES (só relógio) nas medições principais" % [h.date, h.build, ("LONGO" if long else "normal"), (" · CANCELADO no meio" if cancel else "")])
	L.append("")
	L.append("== APARELHO E CONFIGURAÇÃO ==")
	for k in [["Godot", "godot"], ["Renderizador", "renderer"], ["GPU", "gpu"], ["Aparelho", "device"], ["Memória", "memory"], ["Tela", "display"], ["Antisserrilhado", "aa"], ["Motor", "engine"], ["Configurações do jogo", "settings"], ["Gráficos em uso", "graphics"]]:
		L.append("%s: %s" % [k[0], h[k[1]]])
	L.append("Temperatura: %s · frequência dos núcleos: %s" % [_tmax(h.temps), _freqs(h.freqs)])
	L.append("")
	if not gpu_res.is_empty():
		L.append_array(_gpu_lines())
	if not cpu_res.is_empty():
		L.append_array(_cpu_lines())
	if not bench.is_empty():
		L.append_array(_bench_lines())
	if not resp.is_empty():
		L.append_array(_resp_lines())
	if not b5.is_empty():
		L.append_array(_b5_lines())
	L.append_array(loading_lines(_tl_n))
	L.append("")
	L.append("Arquivo .csv com todos os quadros de todas as janelas: colunas " + csv_rows[0])
	return "\n".join(L)

func _gpu_lines() -> PackedStringArray:
	var L := PackedStringArray()
	var b: Dictionary = main.perf.summarize(results[0].base) if not results.is_empty() else {}
	L.append("== EFEITOS GRÁFICOS: UM POR VEZ (mesmo lugar, tudo ligado, sequência base/efeito/base) ==")
	L.append("Como ler: \"ganho\" = quanto o quadro ficou mais curto SEM o efeito, comparado com a média da base medida logo antes e logo depois.")
	L.append("Cada rodada é uma medição independente; o ganho final é a média das rodadas (os valores de cada rodada aparecem entre colchetes).")
	L.append("Quando a GPU é o gargalo, o ganho no quadro mostra o custo do efeito. Se a CPU passar a ser o limite, o ganho no quadro para de crescer —")
	L.append("por isso a última coluna traz o tempo de GPU medido pelo Godot (janela curta no modo completo, com interferência do medidor).")
	if not b.is_empty():
		L.append("BASE (todas as janelas de base juntas): FPS %s · quadro média %s ms · mediana %s · P95 %s · P99 %s · máx %s · ritmo %d%% · %d quadros" % [f1(b.fps), f1(b.avg), f1(b.p50), f1(b.p95), f1(b.p99), f1(b.max), int(round(b.rhythm * 100)), b.n])
		L.append("  fases da base: física %s ms · lógica %s · pós %s · entrada %s · bloco do render %s (preparo do render na CPU %s, medido sem custo)" % [f1(b.phys), f1(b.proc), f1(b.post), f1(b.pre), f1(b.rend), f1(b.setup)])
	if not gpu_base_full.is_empty():
		var fb := gpu_base_full
		L.append("  base no modo completo: GPU %s ms · CPU do render %s ms · espera da GPU/vsync %s · draw calls %d" % [f1(fb.gpu) if int(fb.get("gpu_pos", 0)) > 0 else "não medida", f1(fb.rcpu), _wait_txt(fb.get("wait", 0.0)), int(fb.dc)])
	var rows: Array = []
	for g in gpu_res:
		if g.deltas.is_empty():
			continue
		var vs: Dictionary = main.perf.summarize(_cat(g.vcols))
		var bs: Dictionary = main.perf.summarize(_cat(g.bcols))
		var gain := -_mean(g.deltas)
		var fg := -1.0
		var fdc := -1
		if g.has("full") and g.has("full_base") and int(g.full.get("gpu_pos", 0)) > 0 and int(g.full_base.get("gpu_pos", 0)) > 0:
			fg = g.full_base.gpu - g.full.gpu
			fdc = int(g.full.dc)
		rows.append([gain, g, vs, bs, fg, fdc])
	rows.sort_custom(func(x, y): return x[0] > y[0])
	L.append("")
	L.append("Ordem = maior ganho no quadro primeiro:")
	var pos := 0
	for r in rows:
		pos += 1
		var g: Dictionary = r[1]
		var vs: Dictionary = r[2]
		var bs: Dictionary = r[3]
		L.append("%d) SEM %s: ganho %s ms por quadro %s · FPS %s → %s · P95 %s → %s · P99 %s → %s" % [pos, g.name, f1(r[0]),
			"[" + ", ".join(g.deltas.map(func(d): return f1(-d))) + "]", f1(bs.fps), f1(vs.fps), f1(bs.p95), f1(vs.p95), f1(bs.p99), f1(vs.p99)])
		L.append("     mudança por fase: bloco do render %s ms · física %s · lógica %s%s%s" % [_sgn(_mean(g.drend)), _sgn(_mean(g.dphys)), _sgn(_mean(g.dproc)),
			(" · GPU (modo completo) %s → %s ms (%s), draw calls %d → %d" % [f1(g.full_base.gpu), f1(g.full.gpu), _sgn(g.full.gpu - g.full_base.gpu), int(g.full_base.dc), r[5]]) if r[5] >= 0 else " · GPU (modo completo): não medida",
			(" · pior quadro ao trocar (fora da medição; ex.: compilar shader): %s ms" % f1(g.warm)) if g.warm > 100.0 else ""])
	var byg := rows.filter(func(r): return r[5] >= 0)
	byg.sort_custom(func(x, y): return x[4] > y[4])
	if not byg.is_empty():
		L.append("")
		L.append("Ordem pelo tempo de GPU economizado (modo completo; janela curta, cada efeito contra a própria base):")
		var q := 0
		for r in byg:
			q += 1
			L.append("  %d) %s: GPU %s → %s ms (economia %s ms)" % [q, r[1].name, f1(r[1].full_base.gpu), f1(r[1].full.gpu), f1(r[4])])
	L.append("Obs.: \"Iluminação dos materiais\" também tira as sombras e \"HUD inteiro\" também tira o minimapa — não somar esses ganhos com os outros.")
	L.append("")
	return L

func _cpu_lines() -> PackedStringArray:
	var L := PackedStringArray()
	L.append("== SCRIPTS E FASES DA CPU (3 cenas; janelas sem perfil e com perfil alternadas) ==")
	L.append("Custo do cronômetro (calibração no aparelho): %s µs por chamada medida." % ("%.2f" % cal_us).replace(".", ","))
	L.append("As fases \"sem perfil\" são as medidas oficiais. Os tempos por script vêm das janelas com perfil e já têm o custo do cronômetro descontado.")
	L.append("CPU executando = entrada + física + lógica + pós + CPU do render. A espera pela GPU/vsync é tempo parado, não é trabalho da CPU.")
	L.append("O tempo de GPU corre em paralelo com a CPU: NÃO se soma com as fases.")
	var agg := {}
	for c in cpu_res:
		var o: Dictionary = c.off
		var on: Dictionary = c.on
		var fu: Dictionary = c.full
		L.append("")
		L.append("[%s] %s" % [c.id, c.name])
		if int(o.get("n", 0)) == 0:
			L.append("  (sem dados)")
			continue
		L.append("  SEM perfil: FPS %s · quadro média %s ms · mediana %s · P95 %s · P99 %s · máx %s · ritmo %d%% · %d quadros" % [f1(o.fps), f1(o.avg), f1(o.p50), f1(o.p95), f1(o.p99), f1(o.max), int(round(o.rhythm * 100)), o.n])
		L.append("  fases (média por quadro): entrada %s · FÍSICA %s (scripts %s + motor de física %s; %s passos) · LÓGICA %s · pós %s · bloco do RENDER %s (preparo na CPU %s)" % [f1(o.pre), f1(o.phys), f1(o.phys_sc), f1(o.phys_eng), f1(o.steps), f1(o.proc), f1(o.post), f1(o.rend), f1(o.setup)])
		if int(fu.get("n", 0)) > 0 and fu.get("rcpu", -1.0) >= 0.0:
			var cpu_exec: float = o.pre + o.phys + o.proc + o.post + fu.rcpu
			L.append("  render (janela no modo completo, com interferência): CPU do render %s ms · espera da GPU/vsync %s · GPU %s · draw calls %d" % [f1(fu.rcpu), _wait_txt(fu.get("wait", 0.0)),
				("%s ms" % f1(fu.gpu)) if int(fu.get("gpu_pos", 0)) > 0 else "não medida", int(fu.dc)])
			L.append("  → CPU executando ≈ %s ms por quadro (teto só da CPU ≈ %s FPS) · GPU ≈ %s ms (teto só da GPU ≈ %s FPS)" % [f1(cpu_exec), f1(1000.0 / maxf(cpu_exec, 0.1)),
				f1(fu.gpu) if int(fu.get("gpu_pos", 0)) > 0 else "?", f1(1000.0 / maxf(fu.gpu, 0.1)) if int(fu.get("gpu_pos", 0)) > 0 else "?"])
		var calls_p := 0.0
		var calls_i := 0.0
		for t in c.table:
			calls_p += t[4]
			calls_i += t[5]
		L.append("  custo do PERFIL: quadro %s ms (com %s × sem %s) · física %s · lógica %s · estimativa pela calibração: %s ms (%d chamadas por quadro)" % [_sgn(on.avg - o.avg), f1(on.avg), f1(o.avg),
			_sgn(on.phys - o.phys), _sgn(on.proc - o.proc), f1((calls_p + calls_i) * cal_us / 1000.0), int(calls_p + calls_i)])
		var sp := 0.0
		var si := 0.0
		var rows_p: Array = []
		var rows_i: Array = []
		for t in c.table:
			var mp: float = maxf(0.0, t[1] - t[4] * cal_us / 1000.0)
			var mi: float = maxf(0.0, t[2] - t[5] * cal_us / 1000.0)
			sp += mp
			si += mi
			if mp > 0.005: rows_p.append([t[0], mp, t[3]])
			if mi > 0.005: rows_i.append([t[0], mi, t[3]])
			var a: Dictionary = agg.get(t[0], {})
			a[c.id] = mp + mi
			agg[t[0]] = a
		rows_p.sort_custom(func(x, y): return x[1] > y[1])
		rows_i.sort_custom(func(x, y): return x[1] > y[1])
		L.append("  FÍSICA — scripts _physics_process (ms por quadro; % do total medido pelo perfil):")
		for r in rows_p.slice(0, 14):
			L.append("     %s: %s ms (%d%%) · %d nós" % [r[0], f1(r[1]), int(round(100.0 * r[1] / maxf(sp, 0.001))), r[2]])
		L.append("     soma dos scripts %s ms · física-scripts medida pelo perfmon %s ms → fora dos scripts (laço do perfil, sinais e callbacks do motor) %s ms · motor de física %s ms" % [f1(sp), f1(on.phys_sc), f1(on.phys_sc - sp), f1(on.phys_eng)])
		L.append("  LÓGICA — scripts _process (ms por quadro):")
		for r in rows_i.slice(0, 14):
			L.append("     %s: %s ms (%d%%) · %d nós" % [r[0], f1(r[1]), int(round(100.0 * r[1] / maxf(si, 0.001))), r[2]])
		L.append("     soma dos scripts %s ms · fase lógica medida %s ms → nós nativos do motor (esqueletos, partículas, animações) + laço do perfil %s ms" % [f1(si), f1(on.proc), f1(on.proc - si)])
		var ms: Array = c.main
		if not ms.is_empty():
			L.append("  dentro do main.gd (M_ = física, P_ = _process): " + " · ".join(ms.slice(0, 12).map(func(x): return "%s %s" % [x[0], f1(x[1])])))
		if c.speed >= 0.0:
			L.append("  velocidade do carro: %d km/h" % int(c.speed * 3.6))
		if c.id == "perseguicao":
			L.append("  estrelas no fim: %d" % c.wanted)
		if c.released > 0:
			L.append("  (%d callbacks foram religados pelo próprio jogo e saíram do perfil)" % c.released)
	L.append("")
	L.append("== SCRIPTS MAIS PESADOS (física + lógica, ms por quadro, cronômetro descontado) ==")
	var top: Array = []
	for k in agg:
		var a: Dictionary = agg[k]
		top.append([k, a.get("tudo", 0.0), a.get("dirigindo", 0.0), a.get("perseguicao", 0.0)])
	top.sort_custom(func(x, y): return maxf(x[1], maxf(x[2], x[3])) > maxf(y[1], maxf(y[2], y[3])))
	L.append("script: parado · dirigindo · perseguição")
	for t in top.slice(0, 20):
		L.append("  %s: %s · %s · %s" % [t[0], f1(t[1]), f1(t[2]), f1(t[3])])
	L.append("")
	return L


# ------------------------------------------------------------------ teste de carregamento (operações)
## cronometra no aparelho cada tipo de operação que a montagem do mundo faz; o que custa muito aqui
## e pouco no PC explica por que a abertura e o renascer levam ~120 s no celular
func run_loadbench() -> void:
	if running:
		return
	_begin("operações de carregamento", false)
	bench.clear()
	_place(SPOT, SPOT_YAW, SPOT_PITCH)
	await _wait(2.0)
	var cam: Camera3D = main.cam
	var base: Vector3 = cam.global_position + (-cam.global_transform.basis.z) * 7.0
	var holder := Node3D.new()
	main.add_child(holder)
	# A) GDScript puro (referência de velocidade do processador)
	var t0 := Time.get_ticks_usec()
	var acc := 0.0
	for i in 200000:
		acc += sin(i * 0.001) * 0.5 + float(i % 7)
	bench.append(["GDScript puro (200 mil voltas de conta)", (Time.get_ticks_usec() - t0) / 1000.0, 1, -1.0])
	# B) malhas criadas (envio para a GPU), fora da cena
	var arr := _grid_arrays(2400)
	t0 = Time.get_ticks_usec()
	var keep: Array = []
	for i in 60:
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		keep.append(am)
	bench.append(["ArrayMesh nova com 2.400 vértices (fora da cena)", (Time.get_ticks_usec() - t0) / 1000.0, 60, -1.0])
	await _bench_frames("ArrayMesh nova", 0)
	# C) instâncias com malha e material compartilhados, na frente da câmera
	var bm := BoxMesh.new()
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.7, 0.6, 0.5)
	t0 = Time.get_ticks_usec()
	for i in 150:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = sm
		holder.add_child(mi)
		mi.global_position = base + Vector3((i % 15) * 0.4 - 3.0, (i / 15) * 0.4, 0)
	bench.append(["MeshInstance3D (malha e material iguais) na tela", (Time.get_ticks_usec() - t0) / 1000.0, 150, await _after_frames()])
	# D) material novo com o mesmo shader (só a cor muda)
	t0 = Time.get_ticks_usec()
	for i in 80:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		var m2 := StandardMaterial3D.new()
		m2.albedo_color = Color(randf(), randf(), randf())
		mi.material_override = m2
		holder.add_child(mi)
		mi.global_position = base + Vector3((i % 10) * 0.5 - 2.5, 4.5 + (i / 10) * 0.5, 0)
	bench.append(["Material novo, mesmo tipo (só muda a cor) na tela", (Time.get_ticks_usec() - t0) / 1000.0, 80, await _after_frames()])
	# E) material com combinação nova de recursos (shader novo a compilar)
	var combos := [["rim", "clearcoat"], ["anisotropy"], ["subsurf"], ["refraction"], ["detail", "rim"], ["backlight"], ["heightmap"], ["clearcoat", "backlight"]]
	var tex := ImageTexture.create_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8))
	var ec := 0
	for cb in combos:
		var m3 := StandardMaterial3D.new()
		m3.albedo_color = Color(0.3, 0.5, 0.8)
		for f in cb:
			match f:
				"rim": m3.rim_enabled = true
				"clearcoat": m3.clearcoat_enabled = true
				"anisotropy": m3.anisotropy_enabled = true
				"subsurf": m3.subsurf_scatter_enabled = true
				"refraction": m3.refraction_enabled = true
				"detail":
					m3.detail_enabled = true
					m3.detail_albedo = tex
				"backlight": m3.backlight_enabled = true
				"heightmap":
					m3.heightmap_enabled = true
					m3.heightmap_texture = tex
		t0 = Time.get_ticks_usec()
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = m3
		holder.add_child(mi)
		mi.global_position = base + Vector3(ec * 0.6 - 2.4, -1.0, 0)
		var c_ms := (Time.get_ticks_usec() - t0) / 1000.0
		bench.append(["Material com recursos novos (%s): criar" % "+".join(cb), c_ms, 1, await _after_frames()])
		ec += 1
	# F) corpo estático com caixa (colisão simples)
	t0 = Time.get_ticks_usec()
	for i in 150:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(1, 1, 1)
		cs.shape = bx
		sb.add_child(cs)
		holder.add_child(sb)
		sb.global_position = Vector3(5000 + i * 2.0, 0, 5000)
	bench.append(["StaticBody3D + caixa de colisão", (Time.get_ticks_usec() - t0) / 1000.0, 150, -1.0])
	# G) 300 formas a mais num corpo que já tem 300 (como o corpo da cidade)
	var big := StaticBody3D.new()
	holder.add_child(big)
	big.global_position = Vector3(6000, 0, 6000)
	for i in 300:
		var cs2 := CollisionShape3D.new()
		var b2 := BoxShape3D.new()
		cs2.shape = b2
		cs2.position = Vector3(i * 2.0, 0, 0)
		big.add_child(cs2)
	t0 = Time.get_ticks_usec()
	for i in 300:
		var cs3 := CollisionShape3D.new()
		var b3 := BoxShape3D.new()
		cs3.shape = b3
		cs3.position = Vector3(i * 2.0, 0, 4.0)
		big.add_child(cs3)
	bench.append(["Forma de colisão a mais num corpo grande (300→600)", (Time.get_ticks_usec() - t0) / 1000.0, 300, -1.0])
	# H) colisão por malha (trimesh) de 2.400 vértices
	t0 = Time.get_ticks_usec()
	for i in 10:
		var am2: ArrayMesh = keep[i]
		var sh := am2.create_trimesh_shape()
		var sb2 := StaticBody3D.new()
		var cs4 := CollisionShape3D.new()
		cs4.shape = sh
		sb2.add_child(cs4)
		holder.add_child(sb2)
		sb2.global_position = Vector3(7000 + i * 50.0, 0, 7000)
	bench.append(["Colisão de malha (trimesh, 800 triângulos)", (Time.get_ticks_usec() - t0) / 1000.0, 10, -1.0])
	# H2) o jeito ANTIGO de montar cada caixa da cidade (cria BoxMesh e lê os vértices de volta da GPU)
	t0 = Time.get_ticks_usec()
	for i in 100:
		var bx2 := BoxMesh.new()
		bx2.size = Vector3(1.0 + i * 0.01, 2.0, 3.0)
		var _a = bx2.get_mesh_arrays()
	bench.append(["Caixa da cidade, jeito ANTIGO (BoxMesh + leitura de volta da GPU)", (Time.get_ticks_usec() - t0) / 1000.0, 100, -1.0])
	t0 = Time.get_ticks_usec()
	for i in 100:
		var _b = load("res://scripts/meshcpu.gd").box(Vector3(1.0 + i * 0.01, 2.0, 3.0))
	bench.append(["Caixa da cidade, jeito NOVO (vértices na CPU, Lote 42)", (Time.get_ticks_usec() - t0) / 1000.0, 100, -1.0])
	var mc = load("res://scripts/meshcpu.gd")
	bench.append(["#leituras", float(mc.readbacks), -1, float(mc.avoided)])
	# I) SurfaceTool (como as fachadas/caixas da cidade são montadas)
	t0 = Time.get_ticks_usec()
	for i in 40:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in 200:
			st.set_color(Color(0.5, 0.5, 0.5))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(k, 0, 0))
			st.add_vertex(Vector3(k, 0, 1))
			st.add_vertex(Vector3(k + 1, 0, 0))
		keep.append(st.commit())
	bench.append(["SurfaceTool: 600 vértices + commit", (Time.get_ticks_usec() - t0) / 1000.0, 40, -1.0])
	# J) carros e pedestres do jogo (longe, fora da tela), depois apagados
	t0 = Time.get_ticks_usec()
	var tmp_cars: Array = []
	for i in 6:
		tmp_cars.append(main._spawn_car(Vector3(4000 + i * 12.0, 30.0, 4000), 0.0, Color(0.5, 0.5, 0.5), false, "sedan"))
	bench.append(["Carro do jogo (sedã) criado", (Time.get_ticks_usec() - t0) / 1000.0, 6, await _after_frames()])
	for c in tmp_cars:
		if is_instance_valid(c):
			main.cars.erase(c)
			c.queue_free()
	t0 = Time.get_ticks_usec()
	var tmp_peds: Array = []
	for i in 6:
		var p = load("res://scripts/ped.gd").new()
		main.add_child(p)
		p.setup(main.city.walk_loops[0], 0, main.rng)
		p.position = Vector3(4100 + i * 3.0, 0.3, 4100)
		tmp_peds.append(p)
	bench.append(["Pedestre do jogo criado", (Time.get_ticks_usec() - t0) / 1000.0, 6, await _after_frames()])
	for p in tmp_peds:
		if is_instance_valid(p):
			p.queue_free()
	holder.queue_free()
	keep.clear()
	await _wait(1.0)
	_finish()

func _grid_arrays(nv: int) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	for i in nv:
		vs.append(Vector3(i % 40, (i / 40) % 3, i / 120))
		ns.append(Vector3.UP)
	a[Mesh.ARRAY_VERTEX] = vs
	a[Mesh.ARRAY_NORMAL] = ns
	return a

## duração (ms) dos 3 quadros seguintes: pega o custo que só aparece ao desenhar (ex.: compilar shader)
func _after_frames() -> float:
	var t := Time.get_ticks_usec()
	for i in 3:
		await get_tree().process_frame
	return (Time.get_ticks_usec() - t) / 1000.0

func _bench_frames(_n: String, _x: int) -> void:
	await get_tree().process_frame

func _bench_lines() -> PackedStringArray:
	var L := PackedStringArray()
	L.append("== OPERAÇÕES DE CARREGAMENTO (cronometradas neste aparelho) ==")
	L.append("Cada linha: tempo total · por item · e quanto duraram os 3 quadros desenhados logo depois (custo que só aparece ao desenhar).")
	L.append("Para comparar, no PC de teste: GDScript puro 10 ms · carro 2,1 ms · pedestre 2,1 ms · trimesh 1,2 ms · SurfaceTool 0,11 ms por item.")
	for b in bench:
		if b[0] == "#leituras":
			L.append("  Leituras de vértices de volta da GPU desde a abertura: %d feitas de %d pedidas (o código antigo fazia todas as pedidas)" % [int(b[1]), int(b[3])])
			continue
		var per: float = b[1] / maxf(1.0, float(b[2]))
		L.append("  %s: %s ms no total · %s ms por item%s" % [b[0], f1(b[1]), ("%.2f" % per).replace(".", ","), (" · 3 quadros depois: %s ms" % f1(b[3])) if b[3] >= 0.0 else ""])
	L.append("")
	return L


# ------------------------------------------------------------------ teste de renascer
## morre e renasce sozinho 3 vezes e registra cada quadro dos 15 s seguintes (fases + contadores de física)
func _process(_dt: float) -> void:
	if _rs_on:
		_rs_samples.append([Time.get_ticks_usec(), int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)), int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])

func run_respawn() -> void:
	if running:
		return
	_begin("renascer (5 cenários de morte → hospital)", false)
	main.diag_hold = false          # como no jogo de verdade (a manutenção repõe gente/carros)
	resp.clear()
	var secs := 15.0
	if OS.get_environment("DIAGSECS") != "":
		secs = float(OS.get_environment("DIAGSECS"))
	var scen: Array = ["simples", "perseguicao", "explosoes", "afogado", "aviao"]
	if OS.get_environment("RSCEN") != "":
		scen = OS.get_environment("RSCEN").split(",")
	var nr: int = scen.size()
	for r in nr:
		if cancel: break
		var sname: String = scen[r]
		_status_text(r + 1, nr, "preparando: " + SCEN_NAMES.get(sname, sname), "rodada %d" % (r + 1))
		main.perf.mark("teste renascer %d: preparando %s" % [r + 1, sname])
		await _scenario(sname)
		_status_text(r + 1, nr, "morrendo", "rodada %d" % (r + 1))
		main.perf.mark("teste renascer %d: morte" % (r + 1))
		var nodes_dead: int = get_tree().get_node_count()
		var cars_dead: int = main.cars.size()
		var peds_dead: int = main.peds.size()
		var tmp_dead: int = get_tree().get_nodes_in_group("tmp").size()
		var pol_dead: String = "%d★, %d viaturas/unidades, %d policiais a pé%s" % [main.wanted, main.police.units.size(), main.police.cops.size(), ", helicóptero" if main.police.heli != null else ""]
		main.combat.kill_now()
		var lim := Time.get_ticks_msec() + 20000
		while not main.combat.dead and Time.get_ticks_msec() < lim:
			await get_tree().process_frame
		await _wait(2.0)
		_rs_samples.clear()
		_rs_on = true
		main.perf.rec_start(false)
		var t_rec := Time.get_ticks_usec()
		main.perf.mark("teste renascer %d: botão renascer" % (r + 1))
		var t0 := Time.get_ticks_usec()
		main.combat.request_respawn()
		while main.combat._respawning and Time.get_ticks_msec() < lim + 20000:
			await get_tree().process_frame
		var t_resp := (Time.get_ticks_usec() - t0) / 1000.0
		main.perf.mark("teste renascer %d: acordou no hospital" % (r + 1))
		_status_text(r + 1, 3, "depois de renascer", "medindo %d s" % int(secs))
		await _wait(secs)
		var cols: Array = main.perf.rec_stop()
		_rs_on = false
		_csv("renascer_%d" % (r + 1), cols)
		var sm: Dictionary = main.perf.summarize(cols)
		# quadros longos com o instante (desde o botão) e os contadores de física mais próximos
		var longf: Array = []
		var acc := 0.0
		for i in cols[0].size():
			acc += cols[0][i]
			if cols[0][i] > 150.0 and longf.size() < 20:
				var tu: int = t_rec + int(acc * 1000.0)
				var best: Array = []
				for smp in _rs_samples:
					if best.is_empty() or absi(int(smp[0]) - tu) < absi(int(best[0]) - tu):
						best = smp
				longf.append({"t": acc / 1000.0, "ft": cols[0][i], "pre": cols[1][i], "phys": cols[2][i], "psc": cols[3][i], "steps": cols[4][i],
					"proc": cols[5][i], "post": cols[6][i], "rend": cols[7][i], "act": best[1] if best.size() > 1 else -1, "pairs": best[2] if best.size() > 2 else -1, "nodes": best[3] if best.size() > 3 else -1})
		var amax := 0
		var pmax := 0
		for smp in _rs_samples:
			amax = maxi(amax, smp[1])
			pmax = maxi(pmax, smp[2])
		resp.append({"r": r + 1, "scen": SCEN_NAMES.get(sname, sname), "n_nodes": nodes_dead, "n_cars": cars_dead, "n_peds": peds_dead, "n_tmp": tmp_dead, "pol": pol_dead, "resp_ms": t_resp, "s": sm, "long": longf, "amax": amax, "pmax": pmax,
			"a_end": (_rs_samples[-1][1] if not _rs_samples.is_empty() else -1), "p_end": (_rs_samples[-1][2] if not _rs_samples.is_empty() else -1)})
		await _wait(1.0)
	_finish()

const SCEN_NAMES := {"simples": "morte simples (parado na rua)", "perseguicao": "perseguição 5 estrelas (polícia + exército)",
	"explosoes": "explosões e fogo (carros, molotov)", "afogado": "afogado no mar", "aviao": "queda de avião"}

## monta a situação antes de morrer (o jogador tem vida infinita no teste; a morte vem de kill_now)
func _scenario(name: String) -> void:
	var pp: Vector3 = SPOT
	match name:
		"simples":
			_place(pp, SPOT_YAW, SPOT_PITCH)
			await _wait(3.0)
		"perseguicao":
			_place(pp, SPOT_YAW, SPOT_PITCH)
			main.diag_hold = false
			main.cop_kills = main.ARMY_COP_KILLS
			main._raise_wanted(60)
			main.police.knows = true
			main.police.seen = true
			await _wait(25.0)
		"explosoes":
			_place(pp, SPOT_YAW, SPOT_PITCH)
			var rng := RandomNumberGenerator.new()
			rng.seed = 33
			for k in 10:
				var a := rng.randf() * TAU
				var d := rng.randf_range(10.0, 30.0)
				var c = main._spawn_car(pp + Vector3(cos(a) * d, 0.8, sin(a) * d), rng.randf() * TAU, Color(0.5, 0.1, 0.1))
				await get_tree().process_frame
				main.explode_at(c.global_position, 6.0, 400.0)
				if k % 3 == 0 and main.fire:
					main.fire.molotov_at(pp + Vector3(cos(a + 1.0) * d, 0.2, sin(a + 1.0) * d))
				await _wait(0.4)
			await _wait(4.0)
		"afogado":
			var sp := Vector3(main.world2.SHORE_X + 140.0, main.world2.WATER_Y - 0.5, 0.0)
			main.player.global_position = sp
			main.player.velocity = Vector3.ZERO
			await _wait(6.0)
			main.breath = 0.0
			await _wait(2.0)
		"aviao":
			var pl = main._spawn_arcade("plane", pp + Vector3(0, 140.0, -120.0), 0.0, Color(0.9, 0.9, 0.9))
			await get_tree().process_frame
			main.player.global_position = pl.global_position
			main.vehanim.cancel()
			main.finish_enter(pl)
			pl.throttle = 0.0
			pl.stick = Vector2(0, 0.8)
			await _wait(3.0)
			# motor/asa estouram no ar: o destroço cai girando e explode no chão (como numa queda de verdade)
			if is_instance_valid(pl) and not pl.dead:
				pl.take_damage(99999.0)
			await _wait(9.0)
	main.diag_hold = true

func _resp_lines() -> PackedStringArray:
	var L := PackedStringArray()
	L.append("== RENASCER: morte em %d cenários → hospital ==" % resp.size())
	L.append("O mundo é refeito em vários quadros atrás da tela de carregamento (antes: 1 quadro só).")
	L.append("Cada rodada: tempo do botão até acordar (tela de carregamento) e os quadros dos segundos seguintes.")
	L.append("Quadros longos: instante desde o botão · duração · fases (entrada, física = scripts + motor, lógica, pós, render) · corpos de física ativos · pares de contato · nós.")
	for r in resp:
		var s: Dictionary = r.s
		L.append("")
		L.append("[rodada %d] %s · na hora da morte: %d nós, %d veículos, %d pedestres, %d temporários (efeitos/destroços/corpos) · polícia: %s" % [r.r, r.get("scen", "?"), r.get("n_nodes", 0), r.get("n_cars", 0), r.get("n_peds", 0), r.get("n_tmp", 0), r.get("pol", "?")])
		L.append("  botão → acordou: %s ms · depois: FPS %s · quadro média %s ms · P95 %s · P99 %s · máx %s · travadas %d · >250 ms: %d" % [f1(r.resp_ms), f1(s.get("fps", 0.0)), f1(s.get("avg", 0.0)), f1(s.get("p95", 0.0)), f1(s.get("p99", 0.0)), f1(s.get("max", 0.0)), int(s.get("stutter", 0)), int(s.get("over250", 0))])
		L.append("  física média %s ms (scripts %s + motor %s) · lógica %s · pós %s · render %s · corpos ativos máx %d (fim %d) · pares máx %d (fim %d)" % [f1(s.get("phys", 0.0)), f1(s.get("phys_sc", 0.0)), f1(s.get("phys_eng", 0.0)), f1(s.get("proc", 0.0)), f1(s.get("post", 0.0)), f1(s.get("rend", 0.0)), r.amax, r.a_end, r.pmax, r.p_end])
		for q in r.long:
			L.append("  +%s s: %s ms · entrada %s · física %s (scripts %s + motor %s, %d passos) · lógica %s · pós %s · render %s · ativos %d · pares %d · nós %d" % [f1(q.t), f1(q.ft), f1(q.pre), f1(q.phys), f1(q.psc), f1(q.phys - q.psc), int(q.steps), f1(q.proc), f1(q.post), f1(q.rend), q.act, q.pairs, q.nodes])
	L.append("")
	return L

# ------------------------------------------------------------------ BENCHMARK DE 5 CENAS (antes × depois)
## Mesmas condições sempre: meio-dia, céu limpo, vida infinita, mesmos pontos e mesma sequência de eventos.
## Medição principal no modo Simples (só relógio) + draw calls/triângulos lidos do RenderingServer a cada quadro;
## depois 5 s no modo Completo só para ler a CPU do render e a GPU medidas pelo Godot.
const PED_SCRIPT := preload("res://scripts/ped.gd")
var b5: Array = []
var _b5_extra: Array = []      # nós criados pelo benchmark (pedestres da multidão, carros do combate)
var _b5_combat := false
var _b5_rng := RandomNumberGenerator.new()

const B5_SCENES := [["explorar", "Explorando a cidade a pé (andando em círculo)"],
	["dirigindo", "Dirigindo na avenida com trânsito"],
	["multidao", "Multidão: +30 pedestres em volta do jogador"],
	["perseguicao", "Perseguição policial 3★ (a pé, polícia sabe onde você está)"],
	["combate", "Armas, explosões, molotov e fumaça"]]

func run_bench5() -> void:
	if running:
		return
	_begin("benchmark de 5 cenas", false)
	b5.clear()
	var secs := 20.0
	if OS.get_environment("DIAGSECS") != "":
		secs = float(OS.get_environment("DIAGSECS"))
	var only: String = OS.get_environment("B5ONLY")
	var i := 0
	for sd in B5_SCENES:
		i += 1
		if cancel: break
		if only != "" and not (sd[0] in only.split(",")): continue
		_status_text(i, B5_SCENES.size(), sd[1], "preparando")
		await _b5_setup(sd[0])
		_status_text(i, B5_SCENES.size(), sd[1], "aquecendo")
		await _wait(4.0)
		_status_text(i, B5_SCENES.size(), sd[1], "medindo")
		main.perf.rec_start(false)
		var dc := 0.0
		var pr := 0.0
		var nf := 0
		var end := Time.get_ticks_msec() + int(secs * 1000.0)
		while Time.get_ticks_msec() < end and not cancel:
			await get_tree().process_frame
			dc += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			pr += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			nf += 1
		var cols: Array = main.perf.rec_stop()
		_csv("b5_" + sd[0], cols)
		var r := {"id": sd[0], "name": sd[1], "s": main.perf.summarize(cols), "dc": dc / maxi(nf, 1), "prims": pr / maxi(nf, 1)}
		var ft: PackedFloat32Array = (cols[0] as PackedFloat32Array).duplicate()
		ft.sort()
		var k := maxi(1, ft.size() / 100)
		var w := 0.0
		for j in k:
			w += ft[ft.size() - 1 - j]
		r.low1 = 1000.0 / (w / k) if w > 0.0 else 0.0
		# GPU e CPU do render: janela curta no modo Completo
		main.perf.set_mode(2)
		main.perf.rec_start(true)
		await _wait(5.0)
		var full: Dictionary = main.perf.summarize(main.perf.rec_stop())
		main.perf.set_mode(1)
		r.rcpu = full.get("rcpu", -1.0)
		r.gpu = full.get("gpu", -1.0)
		r.counts = _counts()
		r.wanted = main.wanted
		r.cops = main.police.cops.size() if main.police else 0
		r.units = main.police.units.size() if main.police else 0
		b5.append(r)
		await _b5_teardown(sd[0])
	_finish()

func _b5_setup(id: String) -> void:
	_b5_rng.seed = 4242
	match id:
		"explorar":
			_place(SPOT, SPOT_YAW, SPOT_PITCH)
			_walk = true
		"dirigindo":
			_drive_v = 11.0
			_drive = main._spawn_car(Vector3(-230.0, 0.8, -332.6), PI * 0.5, Color(0.7, 0.1, 0.1), false, "sedan")
			main.player.global_position = _drive.global_position
			main.vehanim.cancel()
			main.finish_enter(_drive)
			main.cam_yaw = -PI * 0.5
		"multidao":
			_place(SPOT, SPOT_YAW, SPOT_PITCH)
			var loops: Array = []
			for l in main.city.walk_loops:
				if (l[0] as Vector3).distance_to(SPOT) < 90.0:
					loops.append(l)
			if loops.is_empty():
				loops = [main.city.walk_loops[0]]
			for k in 30:
				var p = PED_SCRIPT.new()
				main.add_child(p)
				var lp: Array = loops[k % loops.size()]
				p.setup(lp, _b5_rng.randi() % lp.size(), main.rng)
				p.died.connect(main._on_ped_died)
				main.peds.append(p)
				_b5_extra.append(p)
				if k % 6 == 5:
					await get_tree().process_frame
		"perseguicao":
			_place(SPOT, SPOT_YAW, SPOT_PITCH)
			main.diag_hold = false
			main._raise_wanted(6)
			main.police.knows = true
			main.police.seen = true
			main.police.last_known = main.player.global_position
			_walk = true
		"combate":
			_place(SPOT, SPOT_YAW, SPOT_PITCH)
			main.combat.weapon = "smg"
			main.combat.ammo["smg"] = 9999
			main.combat.clip["smg"] = 999
			_b5_combat = true
			_b5_combat_loop()

## combate: tiros contínuos, um carro explode a cada 1,5 s e um molotov a cada 3 s, sempre nos mesmos pontos
func _b5_combat_loop() -> void:
	var k := 0
	while _b5_combat and not cancel:
		if is_instance_valid(main.combat) and main.combat.cool <= 0.0:
			main.combat.clip["smg"] = 999
			main.combat.shoot()
		if k % 45 == 0:
			var a := _b5_rng.randf() * TAU
			var d := _b5_rng.randf_range(12.0, 24.0)
			var c = main._spawn_car(SPOT + Vector3(cos(a) * d, 0.8, sin(a) * d), _b5_rng.randf() * TAU, Color(0.5, 0.1, 0.1))
			_b5_extra.append(c)
			await get_tree().process_frame
			if is_instance_valid(c):
				main.explode_at(c.global_position, 6.0, 400.0)
		if k % 90 == 30 and main.fire:
			var a2 := _b5_rng.randf() * TAU
			main.fire.molotov_at(SPOT + Vector3(cos(a2) * 9.0, 0.2, sin(a2) * 9.0))
		k += 1
		await get_tree().physics_frame

func _b5_teardown(id: String) -> void:
	_walk = false
	main.hud.joy = Vector2.ZERO
	_b5_combat = false
	if id == "dirigindo":
		_end_drive()
	if id == "perseguicao":
		main.wanted = 0
		main.heat = 0.0
		if main.police.has_method("clear"):
			main.police.clear()
		main.diag_hold = true
	for n in _b5_extra:
		if is_instance_valid(n):
			main.peds.erase(n)
			main.cars.erase(n)
			n.queue_free()
	_b5_extra.clear()
	await _wait(1.5)

func _b5_lines() -> PackedStringArray:
	var L := PackedStringArray()
	L.append("== BENCHMARK DE 5 CENAS ==")
	L.append("FPS/quadro/CPU: modo Simples (só relógio). GPU e CPU do render: janela de 5 s no modo Completo (GPU = consultas de tempo do Godot; 0 ou -1 = não medida).")
	L.append("CPU lógica = entrada + física + lógica + pós (thread principal, sem o render). Draw calls e triângulos = média por quadro do RenderingServer (inclui o passe de sombra).")
	for r in b5:
		var s: Dictionary = r.s
		if s.get("n", 0) == 0: continue
		var c: Dictionary = r.counts
		L.append("")
		L.append("[%s] %s" % [r.id, r.name])
		L.append("  FPS médio %.1f · 1%% low %.1f FPS · quadro média %.1f ms · mediana %.1f · P99 %.1f · máx %.1f · travadas %d · ritmo %d%%" % [s.fps, r.low1, s.avg, s.p50, s.p99, s.max, s.stutter, int(s.rhythm * 100.0)])
		L.append("  CPU lógica %.1f ms (física %.1f [scripts %.1f] · lógica %.1f · pós %.1f · entrada %.1f) · CPU do render %.1f ms · GPU %.1f ms" % [s.pre + s.phys + s.proc + s.post, s.phys, s.phys_sc, s.proc, s.post, s.pre, r.rcpu, r.gpu])
		L.append("  draw calls %d · triângulos %d · memória %.0f MB · vídeo %.0f MB · nós %d · veículos ativos %d/%d · pessoas ativas %d/%d%s" % [int(r.dc), int(r.prims), c.mem_mb, c.vmem_mb, c.nodes, c.cars_on, c.cars, c.ppl_on, c.ppl, (" · %d★ %d unidades %d policiais" % [r.wanted, r.units, r.cops]) if r.id == "perseguicao" else ""])
	L.append("")
	return L
