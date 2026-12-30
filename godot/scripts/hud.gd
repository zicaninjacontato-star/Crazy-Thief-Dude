extends CanvasLayer
static var prof_on := false
static var prof_us := 0
## HUD e controles de toque (multitoque): joystick à esquerda, botões à direita, arrastar no meio gira a câmera.

signal enter_pressed
signal jump_pressed
signal weapon_pressed
signal shop_pressed
signal siren_pressed
signal radio_pressed
signal lights_pressed
signal rob_pressed
signal hostage_pressed
signal cam_pressed
signal phone_pressed
signal mask_pressed
var mask_avail := false
var mask_on := false
signal reload_pressed
# ---- editor de HUD: posição/tamanho de cada botão, do minimapa e do joystick (salvo nas configurações)
var layout_ovr := {}          # nome -> [dx, dy, escala]
var hud_alpha := 1.0        # botões e joystick
var mm_alpha := 1.0         # minimapa
var txt_alpha := 1.0        # textos (dinheiro, vida, missão, avisos)
var mm_group: TextureRect      # minimapa pronto (textura do SubViewport mm_vp)
var mm_vp: SubViewport
func _apply_alpha() -> void:
	var lo := 0.3 if edit_mode else 0.0
	root.self_modulate.a = 1.0 if map_full else maxf(lo, hud_alpha)
	if mm_group:
		mm_group.self_modulate.a = maxf(lo, mm_alpha)
	for c in root.get_children():
		if c is Label:
			c.modulate.a = maxf(lo, txt_alpha)
var edit_mode := false
var edit_sel := ""
var edit_block := Rect2()     # painel do editor (os toques ali são dos botões do painel)
var _ed_idx := -1
var _ed_last := Vector2.ZERO

func _ov(k: String) -> Array:
	return layout_ovr.get(k, [0.0, 0.0, 1.0])

func mm_center() -> Vector2:
	var o := _ov("minimap")
	return Vector2(122, 124) + Vector2(o[0], o[1])

func mm_radius() -> float:
	return 110.0 * float(_ov("minimap")[2])

func joy_home(s: Vector2) -> Vector2:
	var o := _ov("joy")
	return Vector2(210, s.y - 128) + Vector2(o[0], o[1])

func edit_scale(f: float) -> void:
	if edit_sel == "":
		return
	var o: Array = _ov(_okey(edit_sel)).duplicate()
	o[2] = clampf(float(o[2]) * f, 0.5, 2.2)
	layout_ovr[_okey(edit_sel)] = o
	root.queue_redraw()

func _edit_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		var p: Vector2 = e.position
		if edit_block.has_point(p):
			return
		if e.pressed:
			_layout()
			var hit := ""
			for k in buttons:
				if buttons[k].has_point(p):
					hit = k
			if hit == "" and p.distance_to(mm_center()) < mm_radius():
				hit = "minimap"
			if hit == "" and p.distance_to(joy_home(root.get_viewport_rect().size)) < R * float(_ov("joy")[2]):
				hit = "joy"
			edit_sel = hit
			_ed_idx = e.index if hit != "" else -1
			_ed_last = p
		elif e.index == _ed_idx:
			_ed_idx = -1
		root.queue_redraw()
	elif e is InputEventScreenDrag and e.index == _ed_idx and edit_sel != "":
		var o: Array = _ov(_okey(edit_sel)).duplicate()
		o[0] = float(o[0]) + e.relative.x
		o[1] = float(o[1]) + e.relative.y
		layout_ovr[_okey(edit_sel)] = o
		root.queue_redraw()

var joy := Vector2.ZERO
var gas := false
var brk := false
var sprint := false
## Lote 40: a pé, CORRER é um botão só: 1 toque liga/desliga a corrida, 2 toques rápidos = pula
var run_on := false
var stamina := -1.0          # 0–1 (barra amarela; <0 = escondida)
var _sprint_tap_ms := -10000
var _sprint_prev := false
var fire := false
var fire_tap := false
var flash := 0.0
var flash_col := Color(0.8, 0, 0)     # cor do clarão (amarelo = nocaute, vermelho = dano/morte)
var dodge_avail := false
signal dodge_pressed
signal crouch_pressed
var crouch_on := false       # agachado (botão aceso)
var wasted := ""
var weapon_text := ""
var big: Label
var cam_drag := Vector2.ZERO

var _joy_id := -1
var _joy_center := Vector2.ZERO
var _cam_id := -1
var _cam_last := Vector2.ZERO
var _btn_ids := {}
var root: Control
var info: Label
var stars: Label
var speed: Label
var hint: Label
var buttons := {}   # nome -> Rect2 (em pixels de tela)
var driving := false
var bike := false
var reload_avail := false      # arma com pente (botão RECARREGAR)             # de bicicleta: aparece o botão PULAR
var money: Label
var clock: Label
var hp := 100.0
var armor := 0.0
var shop_label := ""   # texto do botão de loja (vazio = escondido)
var aim := false
var jump_held := false
var breath := -1.0
var swim_mode := false
var act_held := false        # botão de ação segurado (serviços: socorrer/resgatar)
var enter_held := false      # botão do carro ainda pressionado (segurar = roubar o ônibus)
var passenger := false       # passageiro (Uber/ônibus): sem acelerar/ré
var can_enter := false       # há veículo perto (mostra o botão do carro)
var weapon_kind := "fist"
var action_kind := ""        # enter / exit / buy / carry / drop / trunk
var heli := false
var mm_ctrl: Control
var _mm_t := 0.0
var map_houses: Array = []
var map_runway := Rect2()      # pista do aeroporto (x, z, comprimento, largura)    # [PackedVector2Array] plantas das casas
var zones: Array = []         # [{pos, r, col, ring}] territórios das gangues e zona da polícia
var skulls := 0               # procurado pela gangue (caveiras)
var skull_col := Color.WHITE
var armed := false            # pilotando caça/helicóptero armado
var missile := false
var rise_held := false        # SUBIR (debaixo d'água)
var siren_avail := false      # dirigindo viatura
var siren_on := false
var radio_avail := false      # dirigindo carro comum (rádio)
var radio_on := false
var lights_avail := false     # dirigindo carro (farol liga/desliga)
var lights_on := false
var hbrake_avail := false     # dirigindo carro: FREIO só freia (o botão de baixo é freio + ré)
var hbrk := false
var rob_avail := false        # NPC rendido na mira
var hostage_on := false
var map_route: PackedVector3Array = PackedVector3Array()   # rastro até o destino
var map_waypoint := Vector3.INF
## Lote 45: pontos de interesse do jogador (estrela amarela no minimapa/mapa; tocar em cima remove)
var map_pois: Array = []      # Vector3
var poi_mode := false         # no mapa: tocar marca ponto de interesse em vez do destino
var _mf_touch := {}           # dedos no mapa (pinça)
var _mf_pinch := 0.0
var _mf_btn_down := ""        # botão do mapa pressionado (age ao soltar o dedo)
var _mf_closed_ms := -10000
var map_full := false         # mapa em tela cheia
var map_zoom := 1.0
var map_pan := Vector2(-120.0, 0.0)
var map_island := Rect2(-520.0, -200.0, 756.0, 400.0)
var _mf_drag := -1
var _mf_last := Vector2.ZERO
var _mf_moved := 0.0
var _fire_last := Vector2.ZERO
var crosshair := false
var input_block := false
var tuning := false
var map_blips: Array = []      # [{pos, col}]
var mission_text := ""
var mission_timer := -1.0
var gas_name := "ACEL"
var brk_name := "FREIO"
var stars_blink := false
var mlabel: Label
var _banner: Label
var _banner_t := 0.0
var map_player := Vector3.ZERO
var map_yaw := 0.0
var map_police := Vector3.INF
var map_roads: Array = []      # posições das ruas da grade (x e z)
var map_ext := 160.0
var map_extra: Array = []      # ruas fora da grade [a, b, largura, cor]
var beach := Rect2(236.0, -464.0, 64.0, 928.0)
var map_roadw := 14.0
const R := 100.0
var _vig: TextureRect
var suffocate := 0.0          # 0..1: falta de ar (vinheta escura)
var rating_icon := ""        # avaliação do Uber no canto: star / smile / confused / angry
var rating_t := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS     # o mapa em tela cheia funciona com o jogo pausado
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	root.draw.connect(_draw_controls)
	# vinheta escura da tela de morte
	_vig = TextureRect.new()
	var gt := GradientTexture2D.new()
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	var gr := Gradient.new()
	gr.set_color(0, Color(0, 0, 0, 0.15))
	gr.set_color(1, Color(0, 0, 0, 0.92))
	gt.gradient = gr
	_vig.texture = gt
	_vig.stretch_mode = TextureRect.STRETCH_SCALE
	_vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vig.visible = false
	root.add_child(_vig)
	root.move_child(_vig, 0)
	# minimapa numa camada própria, redesenhada ~12×/s (recortes de polígonos custavam todo quadro)
	mm_ctrl = Control.new()
	mm_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mm_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	# OTIMIZAÇÃO (Lote 40): o minimapa é desenhado num SubViewport pequeno (só o círculo) e
	# só é refeito a 20 Hz; na tela vai como 1 textura com a transparência escolhida. Antes era
	# um CanvasGroup do tamanho da tela inteira: no celular isso copiava a tela toda a cada quadro.
	mm_vp = SubViewport.new()
	mm_vp.transparent_bg = true
	mm_vp.disable_3d = true
	mm_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	mm_vp.size = Vector2i(64, 64)
	add_child(mm_vp)
	mm_vp.add_child(mm_ctrl)
	mm_ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	mm_ctrl.size = root.get_viewport_rect().size
	mm_group = TextureRect.new()
	mm_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mm_group.texture = mm_vp.get_texture()
	mm_group.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	root.add_child(mm_group)
	mm_ctrl.draw.connect(func():
		var r0 := root
		root = mm_ctrl
		_draw_minimap()
		# minimapa = botão de pausa: selo "II" na borda (por cima do minimapa)
		var pc := mm_center() + Vector2(0.74, 0.74) * mm_radius()
		root.draw_circle(pc, 17.0, Color(0, 0, 0, 0.75))
		root.draw_arc(pc, 17.0, 0, TAU, 24, Color(1, 1, 1, 0.85), 2.0)
		root.draw_rect(Rect2(pc + Vector2(-6, -7), Vector2(4, 14)), Color(1, 1, 1))
		root.draw_rect(Rect2(pc + Vector2(2, -7), Vector2(4, 14)), Color(1, 1, 1))
		root = r0)
	info = _label(Vector2(16, 10), 16)
	stars = _label(Vector2(0, 10), 40)
	stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stars.size = Vector2(240, 50)
	stars.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	stars.position = Vector2(-220, 98)
	stars.add_theme_color_override("font_color", Color(1, 0.82, 0.2))
	speed = _label(Vector2(248, 64), 28)
	clock = _label(Vector2(240, 18), 36)
	money = _label(Vector2(0, 0), 44)
	money.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	money.position = Vector2(-300, 44)
	money.size = Vector2(300, 56)
	money.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	money.add_theme_color_override("font_color", Color(0.35, 0.95, 0.35))
	info.position = Vector2(430, 8)
	big = _label(Vector2.ZERO, 84)
	big.size = Vector2(1000, 110)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.add_theme_color_override("font_color", Color(0.85, 0.1, 0.1))
	hint = _label(Vector2(0, 0), 22)
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.position = Vector2(-350, 70)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.size = Vector2(700, 30)
	mlabel = _label(Vector2(0, 0), 22)
	mlabel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mlabel.size = Vector2(700, 60)
	mlabel.add_theme_color_override("font_color", Color(1, 0.9, 0.35))
	mlabel.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.03, 0.03, 0.05, 0.55)
	msb.set_corner_radius_all(8)
	msb.content_margin_left = 10
	msb.content_margin_right = 10
	mlabel.add_theme_stylebox_override("normal", msb)
	_alert = _label(Vector2(0, 0), 21)
	_alert.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert.size = Vector2(760, 34)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.07, 0.72)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	_alert.add_theme_stylebox_override("normal", sb)
	_alert.visible = false
	_banner = _label(Vector2(0, 0), 44)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.size = Vector2(1000, 60)

func _label(pos: Vector2, size: int) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l

## Layout padrão (Lote 39, desenhado pelo usuário): tela de referência 1600×720.
## Botões à direita ancoram na borda direita; os de baixo, na borda de baixo.
var arrows := true          # dirigindo: setas ◀ ▶ (true) ou analógico (false) — Configurações
var arrows_ok := false      # o veículo atual aceita setas (carro/moto/barco; avião e helicóptero usam o analógico)
var minigame := false       # minijogo (academia, basquete, boliche, pênalti, pesca): só ação e sair
var mode := "foot"          # foot / drive / swim / mg (o editor guarda posições por modo)
var steer_l := false
var steer_r := false
signal mg_exit_pressed
signal pause_pressed

func _rc(cx: float, cy: float, r: float, ax := "r", ay := "t") -> Rect2:
	var s := root.get_viewport_rect().size
	var x := cx
	if ax == "r":
		x = s.x - (1600.0 - cx)
	elif ax == "c":
		x = s.x * 0.5 + (cx - 800.0)
	var y := cy if ay == "t" else s.y - (720.0 - cy)
	return Rect2(x - r, y - r, r * 2.0, r * 2.0)

func use_arrows() -> bool:
	return driving and arrows and arrows_ok and not passenger and not tuning

func _okey(k: String) -> String:
	return k if k in ["minimap", "joy"] else mode + ":" + k

var _lay_fr := -1
func _layout() -> void:
	var s := root.get_viewport_rect().size
	buttons.clear()
	mode = "mg" if minigame and not driving else ("drive" if driving else ("swim" if swim_mode else "foot"))
	if mode == "mg":
		# minijogo: só o botão de ação (grande) e o de sair
		if shop_label != "":
			buttons["shop"] = _rc(1456, 590, 118, "r", "b")
		buttons["mg_exit"] = _rc(1524, 358, 66)
		_apply_ovr()
		return
	# esquerda: celular e câmera embaixo do minimapa (todos os modos)
	if not swim_mode:
		buttons["phone"] = _rc(56, 338, 48, "l")
	buttons["cam"] = _rc(170, 340, 52, "l")
	buttons["weapon"] = Rect2(s.x - 252, 70, 212, 78)
	if mode == "drive":
		if use_arrows():
			buttons["left"] = _rc(146, 594, 108, "l", "b")
			buttons["right"] = _rc(426, 598, 112, "l", "b")
		if can_enter or driving:
			buttons["enter"] = _rc(1502, 414, 68)
		if not passenger:
			buttons["gas"] = _rc(1494, 614, 96, "r", "b")
			buttons["brake"] = _rc(1296, 630, 76, "r", "b")
			if hbrake_avail:
				buttons["hbrake"] = _rc(1342, 454, 68)
			if bike:
				buttons["jump"] = _rc(1342, 454, 64)
			if armed:
				buttons["fire"] = _rc(1494, 278, 58)
				buttons["missile"] = _rc(1360, 300, 54)
		# fileira de baixo no meio: ação, sirene, rádio, farol
		var row := []
		if shop_label != "" and (action_kind in ["tune", "fare_on", "fare_off", "mission", "race_menu", "bus_sit", "bus_stand"] or action_kind.begins_with("job_")):
			row.append("shop")
		if siren_avail: row.append("siren")
		if radio_avail: row.append("radio")
		if lights_avail: row.append("lights")
		for i in row.size():
			buttons[row[i]] = _rc(800.0 + (i - (row.size() - 1) * 0.5) * 132.0, 654, 54, "c", "b")
	elif mode == "swim":
		if can_enter:
			buttons["enter"] = _rc(1522, 358, 66)
		if weapon_kind == "harpoon":
			buttons["aim"] = _rc(1370, 429, 70)     # mira do arpão debaixo d'água
		buttons["fire"] = _rc(1212, 446, 62)
		buttons["jump"] = _rc(1280, 602, 84, "r", "b")      # MERGULHAR
		buttons["rise"] = _rc(1484, 598, 88, "r", "b")      # SUBIR
		buttons["sprint"] = _rc(1110, 640, 52, "r", "b")    # nadar rápido
		if shop_label != "":
			buttons["shop"] = _rc(1418, 274, 52)
	else:
		# a pé
		buttons["fire2"] = _rc(293, 262, 56, "l")         # atirar com o polegar esquerdo
		if shop_label != "":
			buttons["shop"] = _rc(1418, 274, 52)
		if can_enter:
			buttons["enter"] = _rc(1534, 334, 60)
		buttons["aim"] = _rc(1426, 412, 58)
		buttons["fire"] = _rc(1309, 510, 72, "r", "b")
		buttons["sprint"] = _rc(1477, 586, 88, "r", "b")      # correr (1 toque) / pular (2 toques)
		buttons["crouch"] = _rc(1318, 654, 46, "r", "b")
		if dodge_avail:
			buttons["dodge"] = _rc(1180, 520, 46, "r", "b")
		if rob_avail or hostage_on:
			buttons["hostage"] = _rc(1194, 290, 46)
		if rob_avail and not hostage_on:
			buttons["rob"] = _rc(1300, 300, 46)
		if mask_avail:
			buttons["mask"] = _rc(296, 374, 38, "l")
	if reload_avail and not driving:
		buttons["reload"] = _rc(1310, 109, 32)
	# passageiro (ônibus/Uber): só descer, sentar/levantar, câmera e celular
	if passenger:
		for k in ["gas", "brake", "hbrake", "lights", "fire", "fire2", "jump", "sprint", "aim", "weapon", "reload", "missile", "siren", "radio", "rob", "hostage", "crouch", "left", "right"]:
			buttons.erase(k)
	# na oficina: nada de sair do carro/acelerar (o painel da oficina controla tudo)
	if tuning:
		for k in ["enter", "gas", "brake", "hbrake", "lights", "fire", "fire2", "missile", "siren", "radio", "shop", "weapon", "phone", "left", "right"]:
			buttons.erase(k)
	_apply_ovr()

## editor de HUD: deslocamento e escala de cada botão (em volta do centro), por modo
func _apply_ovr() -> void:
	for k in buttons.keys():
		var ok := _okey(k)
		if layout_ovr.has(ok):
			var o: Array = layout_ovr[ok]
			var r: Rect2 = buttons[k]
			var sz: Vector2 = r.size * float(o[2])
			buttons[k] = Rect2(r.get_center() + Vector2(o[0], o[1]) - sz * 0.5, sz)

## aviso pequeno no topo (segurança/exército): claro, mas sem tapar a visão
var _alert: Label
var _alert_t := 0.0
func alert(text: String, col: Color, secs := 3.0) -> void:
	_alert.text = text
	_alert.add_theme_color_override("font_color", col)
	_alert_t = secs

func banner(text: String, col: Color, secs := 3.5) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", col)
	_banner_t = secs

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton:
		_root_t = 0.0          # resposta imediata ao toque
	if edit_mode:
		_edit_input(e)
		return
	if input_block or not visible:
		return
	# celular, menus e roleta por cima: o toque é deles (nada de abrir a roleta ao tirar foto)
	var mn = get_parent()
	if mn and mn.get("phone") != null and mn.phone and mn.phone.is_open():
		_release_all()
		return
	if mn and mn.get("ui") != null and mn.ui and (mn.ui.overlay != null or mn.ui.wheel != null):
		_release_all()
		return
	# vários eventos de toque no mesmo quadro (multitoque) usam o mesmo layout
	var fr := Engine.get_process_frames()
	if fr != _lay_fr or e is InputEventScreenTouch:
		_lay_fr = fr
		_layout()
	if map_full:
		_map_input(e)
		return
	if e is InputEventScreenTouch:
		var p: Vector2 = e.position
		if e.pressed and p.distance_to(mm_center()) < mm_radius() and not input_block and mode != "mg" and Time.get_ticks_msec() - _mf_closed_ms > 500:
			pause_pressed.emit()     # tocar no minimapa = pausa (com o mapa)
			return
		if e.pressed:
			for k in buttons:
				if buttons[k].has_point(p):
					_btn_ids[e.index] = k
					_press(k, true)
					return
			if p.x < root.get_viewport_rect().size.x * 0.4 and _joy_id < 0 and not use_arrows() and mode != "mg":
				_joy_id = e.index
				_joy_center = p
				joy = Vector2.ZERO
			elif _cam_id < 0:
				_cam_id = e.index
				_cam_last = p
		else:
			if _btn_ids.has(e.index):
				_press(_btn_ids[e.index], false)
				_btn_ids.erase(e.index)
			if e.index == _joy_id:
				_joy_id = -1
				joy = Vector2.ZERO
			if e.index == _cam_id:
				_cam_id = -1
		root.queue_redraw()
	elif e is InputEventScreenDrag:
		# arrastar o dedo que está no ATIRAR também gira a câmera (atirar e mirar com um dedo só)
		if _btn_ids.get(e.index, "") in ["fire", "fire2", "aim"]:
			cam_drag += e.relative
			root.queue_redraw()
			return
		if e.index == _joy_id:
			var d: Vector2 = (e.position - _joy_center) / (R * float(_ov("joy")[2]))
			joy = d.limit_length(1.0)
		elif e.index == _cam_id:
			cam_drag += e.position - _cam_last
			_cam_last = e.position
		root.queue_redraw()

func _arrow_joy() -> void:
	joy = Vector2(float(steer_r) - float(steer_l), 0.0)

func _release_all() -> void:
	for idx in _btn_ids.keys():
		_press(_btn_ids[idx], false)
	_btn_ids.clear()
	_joy_id = -1
	_cam_id = -1
	joy = Vector2.ZERO

func _press(k: String, on: bool) -> void:
	match k:
		"enter":
			enter_held = on
			if on: enter_pressed.emit()
		"jump":
			jump_held = on
			if on: jump_pressed.emit()
		"gas": gas = on
		"brake": brk = on
		"hbrake": hbrk = on
		"sprint":
			if mode == "foot":
				if on:
					var now := Time.get_ticks_msec()
					if now - _sprint_tap_ms < 320:
						# 2º toque: desfaz a troca do 1º e pula
						run_on = _sprint_prev
						_sprint_tap_ms = -10000
						jump_pressed.emit()
					else:
						_sprint_prev = run_on
						run_on = not run_on
						_sprint_tap_ms = now
				sprint = run_on
			else:
				sprint = on
		"fire", "fire2":
			fire = on
			if on: fire_tap = true     # toque rápido (aperta e solta no mesmo quadro) não se perde
		"left":
			steer_l = on
			_arrow_joy()
		"right":
			steer_r = on
			_arrow_joy()
		"mg_exit":
			if on: mg_exit_pressed.emit()
		"missile": missile = on
		"aim":
			if on: aim = not aim
		"weapon":
			if on: weapon_pressed.emit()
		"shop":
			act_held = on
			if on: shop_pressed.emit()
		"rise": rise_held = on
		"cam":
			if on: cam_pressed.emit()
		"phone":
			if on: phone_pressed.emit()
		"mask":
			if on: mask_pressed.emit()
		"reload":
			if on: reload_pressed.emit()
		"dodge":
			if on: dodge_pressed.emit()
		"crouch":
			if on: crouch_pressed.emit()
		"siren":
			if on: siren_pressed.emit()
		"radio":
			if on: radio_pressed.emit()
		"lights":
			if on: lights_pressed.emit()
		"rob":
			if on: rob_pressed.emit()
		"hostage":
			if on: hostage_pressed.emit()

func _draw_controls() -> void:
	if map_full:
		_draw_full_map()
		return
	if wasted != "":
		return
	if rating_t > 0.0:
		_draw_rating()
	_layout()
	var s := root.get_viewport_rect().size
	var c := _joy_center if _joy_id >= 0 else joy_home(s)
	var jv := joy
	var jr := R * float(_ov("joy")[2])
	var mn2 = get_parent()
	if mn2 and mn2.get("phone") != null and mn2.phone and mn2.phone.is_open():
		# celular aberto: um joystick só (o do celular, desenhado aqui no lugar do HUD)
		c = mn2.phone._jc if mn2.phone._jid != -1 else joy_home(s)
		jv = mn2.phone.joy
	if not use_arrows() and mode != "mg":
		root.draw_circle(c, jr, Color(0, 0, 0, 0.28))
		root.draw_arc(c, jr, 0, TAU, 48, Color(1, 1, 1, 0.5), 3.0)
		root.draw_circle(c + jv * jr, 0.42 * jr, Color(1, 1, 1, 0.75))

	if flash > 0.0:
		root.draw_rect(Rect2(Vector2.ZERO, s), Color(flash_col.r, flash_col.g, flash_col.b, flash))
	if mode != "mg":
		_draw_bars(s)
	# caveiras da gangue (embaixo das estrelas), na cor da gangue que está atrás de você
	if skulls > 0:
		for i in 4:
			_skull(Vector2(s.x - 300 + i * 38, 214), 15.0, skull_col, i < skulls)
	if crosshair:
		var cc := s * 0.5
		for v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			root.draw_line(cc + v * 6.0, cc + v * 16.0, Color(1, 1, 1, 0.9), 2.5)
		root.draw_circle(cc, 2.0, Color(1, 0.2, 0.2))
	var font := ThemeDB.fallback_font
	for k in buttons:
		var r: Rect2 = buttons[k]
		var on: bool = k in _btn_ids.values() or (k == "aim" and aim) or (k == "siren" and siren_on) or (k == "lights" and lights_on) or (k == "crouch" and crouch_on) or (k == "sprint" and mode == "foot" and run_on)
		var c2 := r.get_center()
		var rad := minf(r.size.x, r.size.y) * 0.5
		var white := Color(1, 1, 1, 0.92)
		if k == "weapon":
			var rr := Rect2(r.position, r.size)
			root.draw_rect(rr, Color(0, 0, 0, 0.4))
			root.draw_rect(rr, Color(1, 1, 1, 0.55), false, 2.0)
			_icon("w_" + weapon_kind, c2 + Vector2(0, -10), 30.0, white)
			var am := weapon_text.substr(weapon_text.find("  ") + 2) if weapon_text.find("  ") >= 0 else ""
			root.draw_string(font, r.position + Vector2(0, r.size.y - 8), am, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 18, white)
			continue
		root.draw_circle(c2, rad, Color(0, 0, 0, 0.32 if not on else 0.5))
		root.draw_arc(c2, rad, 0, TAU, 40, Color(1, 0.85, 0.3, 0.95) if on else Color(1, 1, 1, 0.6), 2.5)
		var ik: String = k
		match k:
			"enter": ik = "exit" if driving else "car"
			"jump": ik = "dive" if swim_mode else "jump"
			"fire2": ik = "fire"
			"left": ik = "s_left"
			"right": ik = "s_right"
			"mg_exit": ik = "exit"
			"sprint": ik = "run_jump" if mode == "foot" else "run"
			"gas": ik = "up" if heli else "gas"
			"brake": ik = "down" if heli else "brake"
			"shop":
				ik = "a_" + action_kind
				if not (ik in A_ICONS):
					ik = "a_hand"          # ação sem desenho próprio: mão
			"hostage": ik = "release" if hostage_on else "hostage"
		_icon(ik, c2, rad * 0.62, white)
	if edit_mode:
		_draw_edit(s)

## editor de HUD: contorno em tudo que pode ser movido; o selecionado em amarelo
func _draw_edit(s: Vector2) -> void:
	root.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.18))
	var y := Color(1, 0.85, 0.2)
	var w := Color(1, 1, 1, 0.7)
	for k in buttons:
		root.draw_rect(buttons[k].grow(3), y if k == edit_sel else w, false, 3.0 if k == edit_sel else 1.5)
	root.draw_arc(mm_center(), mm_radius() + 4, 0, TAU, 48, y if edit_sel == "minimap" else w, 3.0 if edit_sel == "minimap" else 1.5)
	root.draw_arc(joy_home(s), R * float(_ov("joy")[2]) + 4, 0, TAU, 48, y if edit_sel == "joy" else w, 3.0 if edit_sel == "joy" else 1.5)
	var font := ThemeDB.fallback_font
	root.draw_string(font, Vector2(20, s.y - 16), "Arraste um botão para mover · selecione e use − / + para o tamanho", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1))

const A_ICONS := ["a_beachshop", "a_bus_sit", "a_bus_stand", "a_buy", "a_carry", "a_chest", "a_chute", "a_drop", "a_eat", "a_enter", "a_exit", "a_mission", "a_race_menu", "a_rob", "a_roof_in", "a_roof_out", "a_sleep", "a_snack", "a_trunk", "a_tune"]

## ícones vetoriais dos botões
func _icon(kind: String, c: Vector2, r: float, col: Color) -> void:
	var w := maxf(2.0, r * 0.13)
	match kind:
		"run":
			_figure(c, r, col, w, [Vector2(-0.35, -0.2), Vector2(0.4, -0.45)], [Vector2(0.45, 0.85), Vector2(-0.5, 0.65)], 0.18)
		"run_jump":
			# correr (1 toque) / pular (2 toques): boneco correndo + "×2" com seta para cima
			_figure(c + Vector2(-r * 0.15, 0), r * 0.9, col, w, [Vector2(-0.35, -0.2), Vector2(0.4, -0.45)], [Vector2(0.45, 0.85), Vector2(-0.5, 0.65)], 0.18)
			var up := c + Vector2(r * 0.62, -r * 0.35)
			root.draw_colored_polygon(PackedVector2Array([up + Vector2(0, -0.3) * r, up + Vector2(0.2, -0.05) * r, up + Vector2(-0.2, -0.05) * r]), col)
			root.draw_string(ThemeDB.fallback_font, up + Vector2(-r * 0.25, r * 0.3), "×2", HORIZONTAL_ALIGNMENT_LEFT, -1, int(maxf(10.0, r * 0.38)), col)
		"jump":
			_figure(c, r, col, w, [Vector2(-0.5, -0.85), Vector2(0.5, -0.85)], [Vector2(-0.3, 0.45), Vector2(0.35, 0.4)], 0.0)
		"dive":
			_figure(c + Vector2(0, -r * 0.2), r * 0.75, col, w, [Vector2(-0.3, 0.6), Vector2(0.3, 0.6)], [Vector2(-0.2, -0.9), Vector2(0.2, -0.9)], 0.0)
			for i in 3:
				var y := c.y + r * (0.55 + i * 0.0)
				root.draw_line(Vector2(c.x - r * 0.8 + i * r * 0.55, y), Vector2(c.x - r * 0.55 + i * r * 0.55, y - r * 0.15), col, w * 0.7)
		"aim":
			root.draw_arc(c, r * 0.7, 0, TAU, 32, col, w)
			for v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				root.draw_line(c + v * r * 0.35, c + v * r * 1.0, col, w)
			root.draw_circle(c, w * 0.8, Color(1, 0.3, 0.3))
		"missile":
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.9) * r, c + Vector2(0.22, -0.5) * r, c + Vector2(0.22, 0.5) * r, c + Vector2(-0.22, 0.5) * r, c + Vector2(-0.22, -0.5) * r]), col)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.22, 0.25) * r, c + Vector2(-0.5, 0.75) * r, c + Vector2(-0.22, 0.6) * r]), col)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0.22, 0.25) * r, c + Vector2(0.5, 0.75) * r, c + Vector2(0.22, 0.6) * r]), col)
			root.draw_circle(c + Vector2(0, 0.85) * r, r * 0.16, Color(1, 0.55, 0.15))
		"fire":
			var pts := PackedVector2Array([c + Vector2(-0.25, 0.75) * r, c + Vector2(-0.25, -0.2) * r, c + Vector2(0, -0.8) * r, c + Vector2(0.25, -0.2) * r, c + Vector2(0.25, 0.75) * r])
			root.draw_colored_polygon(pts, Color(0.95, 0.75, 0.3))
			root.draw_line(c + Vector2(-0.3, 0.55) * r, c + Vector2(0.3, 0.55) * r, Color(0.5, 0.35, 0.1), w)
		"car":
			_car_icon(c, r, col, false)
		"crouch":
			# agachar: boneco de cócoras
			root.draw_circle(c + Vector2(0.1, -0.5) * r, r * 0.17, col)
			root.draw_line(c + Vector2(0.05, -0.32) * r, c + Vector2(-0.2, 0.15) * r, col, 3.0)
			root.draw_line(c + Vector2(-0.2, 0.15) * r, c + Vector2(0.3, 0.2) * r, col, 3.0)
			root.draw_line(c + Vector2(0.3, 0.2) * r, c + Vector2(0.2, 0.7) * r, col, 3.0)
			root.draw_line(c + Vector2(-0.2, 0.15) * r, c + Vector2(-0.3, 0.7) * r, col, 3.0)
			root.draw_line(c + Vector2(0.0, -0.15) * r, c + Vector2(0.4, -0.05) * r, col, 3.0)
			root.draw_line(c + Vector2(-0.7, 0.75) * r, c + Vector2(0.7, 0.75) * r, col, 2.0)
		"dodge":
			# esquiva: boneco inclinado com traços de movimento
			root.draw_circle(c + Vector2(0.25, -0.55) * r, r * 0.16, col)
			root.draw_line(c + Vector2(0.18, -0.38) * r, c + Vector2(-0.12, 0.2) * r, col, 3.0)
			root.draw_line(c + Vector2(-0.12, 0.2) * r, c + Vector2(0.2, 0.7) * r, col, 3.0)
			root.draw_line(c + Vector2(-0.12, 0.2) * r, c + Vector2(-0.45, 0.65) * r, col, 3.0)
			root.draw_line(c + Vector2(0.05, -0.2) * r, c + Vector2(0.45, -0.1) * r, col, 3.0)
			for k in 3:
				root.draw_line(c + Vector2(-0.75, -0.35 + k * 0.25) * r, c + Vector2(-0.4, -0.35 + k * 0.25) * r, col, 2.0)
		"reload":
			# recarregar: seta circular
			root.draw_arc(c, r * 0.55, 0.4, TAU - 0.5, 20, col, 3.0)
			var tip := c + Vector2(cos(0.4), sin(0.4)) * r * 0.55
			root.draw_colored_polygon(PackedVector2Array([tip + Vector2(-0.05, -0.38) * r, tip + Vector2(0.3, 0.05) * r, tip + Vector2(-0.32, 0.12) * r]), col)
		"mask":
			# máscara: rosto com dois olhos (riscado quando está no rosto)
			root.draw_arc(c, r * 0.7, 0, TAU, 20, col, 2.5)
			root.draw_circle(c + Vector2(-0.25, -0.1) * r, r * 0.13, col)
			root.draw_circle(c + Vector2(0.25, -0.1) * r, r * 0.13, col)
			if mask_on:
				root.draw_line(c + Vector2(-0.7, 0.7) * r, c + Vector2(0.7, -0.7) * r, col, 2.5)
		"phone":
			# celular: corpo + tela + botão
			root.draw_rect(Rect2(c + Vector2(-0.42, -0.78) * r, Vector2(0.84, 1.56) * r), col, false, 2.5)
			root.draw_rect(Rect2(c + Vector2(-0.3, -0.6) * r, Vector2(0.6, 1.0) * r), Color(col.r, col.g, col.b, 0.5))
			root.draw_circle(c + Vector2(0, 0.6) * r, r * 0.08, col)
		"cam":
			# câmera: corpo + lente
			root.draw_rect(Rect2(c + Vector2(-0.75, -0.45) * r, Vector2(1.5, 1.0) * r), col, false, 2.5)
			root.draw_arc(c + Vector2(0, 0.05) * r, r * 0.32, 0, TAU, 20, col, 2.5)
			root.draw_rect(Rect2(c + Vector2(-0.35, -0.65) * r, Vector2(0.4, 0.2) * r), col)
		"exit":
			root.draw_rect(Rect2(c + Vector2(-0.7, -0.8) * r, Vector2(0.8, 1.6) * r), col, false, w)
			root.draw_line(c + Vector2(-0.1, 0) * r, c + Vector2(0.9, 0) * r, col, w)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0.95, 0) * r, c + Vector2(0.6, -0.3) * r, c + Vector2(0.6, 0.3) * r]), col)
		"s_left", "s_right":
			var sg := -1.0 if kind == "s_left" else 1.0
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0.85 * sg, 0) * r, c + Vector2(-0.05 * sg, -0.75) * r, c + Vector2(-0.05 * sg, -0.28) * r, c + Vector2(-0.8 * sg, -0.28) * r, c + Vector2(-0.8 * sg, 0.28) * r, c + Vector2(-0.05 * sg, 0.28) * r, c + Vector2(-0.05 * sg, 0.75) * r]), col)
		"gas", "up":
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.8) * r, c + Vector2(0.7, 0.1) * r, c + Vector2(0.25, 0.1) * r, c + Vector2(0.25, 0.8) * r, c + Vector2(-0.25, 0.8) * r, c + Vector2(-0.25, 0.1) * r, c + Vector2(-0.7, 0.1) * r]), col)
		"brake", "down":
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0, 0.8) * r, c + Vector2(0.7, -0.1) * r, c + Vector2(0.25, -0.1) * r, c + Vector2(0.25, -0.8) * r, c + Vector2(-0.25, -0.8) * r, c + Vector2(-0.25, -0.1) * r, c + Vector2(-0.7, -0.1) * r]), Color(1, 0.45, 0.4) if kind == "brake" else col)
		"a_hand":
			# mão aberta: palma + 4 dedos + polegar
			root.draw_rect(Rect2(c + Vector2(-0.42, -0.05) * r, Vector2(0.84, 0.75) * r), col)
			for k in 4:
				var fx := -0.38 + k * 0.255
				var fl: float = [0.62, 0.78, 0.74, 0.55][k]
				root.draw_rect(Rect2(c + Vector2(fx, -0.05 - fl) * r, Vector2(0.19, fl) * r), col)
				root.draw_circle(c + Vector2(fx + 0.095, -0.05 - fl) * r, 0.095 * r, col)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0.42, 0.25) * r, c + Vector2(0.8, -0.15) * r, c + Vector2(0.9, -0.02) * r, c + Vector2(0.5, 0.5) * r]), col)
		"a_enter", "a_exit":
			root.draw_rect(Rect2(c + Vector2(-0.5, -0.85) * r, Vector2(1.0, 1.7) * r), col, false, w)
			root.draw_circle(c + Vector2(0.28, 0.05) * r, w, col)
		"a_chute":
			root.draw_arc(c + Vector2(0, -0.15) * r, r * 0.75, PI, TAU, 18, Color(0.95, 0.5, 0.15), w * 1.6)
			for xx in [-0.7, -0.25, 0.25, 0.7]:
				root.draw_line(c + Vector2(xx, -0.15) * r, c + Vector2(0, 0.6) * r, col, w * 0.5)
			root.draw_circle(c + Vector2(0, 0.7) * r, r * 0.13, col)
		"a_chest":
			root.draw_rect(Rect2(c + Vector2(-0.75, -0.2) * r, Vector2(1.5, 0.9) * r), Color(0.55, 0.33, 0.15))
			root.draw_rect(Rect2(c + Vector2(-0.75, -0.55) * r, Vector2(1.5, 0.35) * r), Color(0.45, 0.27, 0.12))
			root.draw_rect(Rect2(c + Vector2(-0.12, -0.3) * r, Vector2(0.24, 0.3) * r), Color(1, 0.82, 0.25))
		"a_beachshop", "a_buy":
			root.draw_rect(Rect2(c + Vector2(-0.6, -0.3) * r, Vector2(1.2, 1.1) * r), col)
			root.draw_arc(c + Vector2(0, -0.3) * r, r * 0.35, PI, TAU, 16, col, w)
			root.draw_string(ThemeDB.fallback_font, c + Vector2(-0.3, 0.55) * r, "$", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.8), Color(0.1, 0.5, 0.15))
		"a_carry", "a_drop":
			root.draw_circle(c + Vector2(0, 0.2) * r, r * 0.45, col)
			for i in 4:
				root.draw_line(c + Vector2(-0.35 + i * 0.23, -0.05) * r, c + Vector2(-0.35 + i * 0.23, -0.75) * r, col, w * 1.3)
			if kind == "a_drop":
				root.draw_line(c + Vector2(0.7, -0.6) * r, c + Vector2(0.7, 0.7) * r, Color(1, 0.4, 0.4), w)
		"a_trunk":
			_car_icon(c + Vector2(0, 0.15) * r, r * 0.9, col, true)
		"rise":
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.85) * r, c + Vector2(0.6, -0.15) * r, c + Vector2(-0.6, -0.15) * r]), col)
			root.draw_line(c + Vector2(0, -0.2) * r, c + Vector2(0, 0.55) * r, col, w * 1.4)
			for i in 3:
				root.draw_arc(c + Vector2((i - 1) * 0.45, 0.8) * r, r * 0.22, PI, TAU, 8, Color(0.5, 0.8, 1.0), w * 0.6)
		"siren":
			root.draw_rect(Rect2(c + Vector2(-0.8, 0.1) * r, Vector2(1.6, 0.35) * r), col)
			root.draw_circle(c + Vector2(-0.35, -0.1) * r, r * 0.3, Color(1, 0.2, 0.2) if siren_on else Color(0.5, 0.2, 0.2))
			root.draw_circle(c + Vector2(0.35, -0.1) * r, r * 0.3, Color(0.25, 0.45, 1.0) if siren_on else Color(0.2, 0.25, 0.5))
			if siren_on:
				for a in [-0.9, -0.5, 0.5, 0.9]:
					var d := Vector2(sin(a), -cos(a))
					root.draw_line(c + Vector2(0, -0.1) * r + d * r * 0.6, c + Vector2(0, -0.1) * r + d * r * 0.95, col, w * 0.7)
		"hbrake":
			# freio: símbolo do pedal/aviso de freio — círculo com parênteses dos lados
			root.draw_arc(c, r * 0.55, 0, TAU, 28, Color(1, 0.45, 0.4), w * 1.1)
			root.draw_arc(c, r * 0.85, PI * 0.72, PI * 1.28, 10, Color(1, 0.45, 0.4), w)
			root.draw_arc(c, r * 0.85, -PI * 0.28, PI * 0.28, 10, Color(1, 0.45, 0.4), w)
			root.draw_line(c + Vector2(0, -0.3) * r, c + Vector2(0, 0.1) * r, col, w * 1.2)
			root.draw_circle(c + Vector2(0, 0.3) * r, r * 0.08, col)
		"lights":
			# farol: lente em "D" com fachos; amarelo quando ligado
			var lc := Color(1, 0.9, 0.35) if lights_on else col
			var pts := PackedVector2Array()
			for i in 13:
				var a := -PI * 0.5 + PI * i / 12.0
				pts.append(c + Vector2(-0.45 + cos(a) * 0.5, sin(a) * 0.5) * r)
			pts.append(c + Vector2(-0.45, 0.5) * r)
			root.draw_colored_polygon(pts, lc)
			for i in 3:
				var y := (i - 1) * 0.38
				root.draw_line(c + Vector2(0.2, y) * r, c + Vector2(0.85, y + 0.12) * r, lc if lights_on else Color(col, 0.5), w)
			if not lights_on:
				root.draw_line(c + Vector2(-0.8, 0.8) * r, c + Vector2(0.8, -0.8) * r, Color(1, 0.4, 0.4), w)
		"radio":
			# rádio: caixa com alto-falante, antena e ondas quando ligado
			root.draw_rect(Rect2(c + Vector2(-0.8, -0.35) * r, Vector2(1.6, 0.95) * r), col, false, w)
			root.draw_circle(c + Vector2(-0.35, 0.12) * r, r * 0.26, col)
			for q in 3:
				root.draw_line(c + Vector2(0.15, -0.15 + q * 0.18) * r, c + Vector2(0.65, -0.15 + q * 0.18) * r, col, w * 0.6)
			root.draw_line(c + Vector2(0.4, -0.35) * r, c + Vector2(0.75, -0.85) * r, col, w * 0.7)
			if radio_on:
				for q in 2:
					root.draw_arc(c + Vector2(0.75, -0.85) * r, r * (0.2 + q * 0.18), -PI * 0.8, -PI * 0.2, 6, Color(0.5, 0.9, 1.0), w * 0.6)
		"rob":
			root.draw_rect(Rect2(c + Vector2(-0.7, -0.35) * r, Vector2(1.4, 0.8) * r), Color(0.3, 0.75, 0.35))
			root.draw_string(ThemeDB.fallback_font, c + Vector2(-0.25, 0.3) * r, "$", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.9), Color(0.05, 0.25, 0.08))
		"hostage", "release":
			_figure(c + Vector2(-0.3, 0.05) * r, r * 0.8, col, w, [Vector2(-0.4, -0.9), Vector2(0.4, -0.9)], [Vector2(-0.3, 0.9), Vector2(0.3, 0.9)], 0.0)
			_poly(c + Vector2(0.55, -0.2) * r, r * 0.55, [[-0.8, -0.35], [0.8, -0.35], [0.8, 0.0], [-0.1, 0.0], [-0.25, 0.75], [-0.65, 0.75], [-0.5, 0.0], [-0.8, 0.0]], col)
			if kind == "release":
				root.draw_line(c + Vector2(-0.85, -0.85) * r, c + Vector2(0.85, 0.85) * r, Color(1, 0.35, 0.3), w * 1.2)
		"a_eat":
			root.draw_arc(c + Vector2(0, -0.1) * r, r * 0.75, PI, TAU, 16, Color(0.95, 0.7, 0.3), w * 2.0)
			root.draw_rect(Rect2(c + Vector2(-0.8, 0.0) * r, Vector2(1.6, 0.25) * r), Color(0.45, 0.25, 0.1))
			root.draw_rect(Rect2(c + Vector2(-0.8, 0.3) * r, Vector2(1.6, 0.2) * r), Color(0.95, 0.7, 0.3))
		"a_snack":
			root.draw_rect(Rect2(c + Vector2(-0.45, -0.7) * r, Vector2(0.9, 1.4) * r), Color(0.95, 0.3, 0.2))
			root.draw_rect(Rect2(c + Vector2(-0.3, -0.25) * r, Vector2(0.6, 0.4) * r), Color(1, 0.9, 0.3))
		"a_rob":
			_poly(c + Vector2(-0.25, 0.1) * r, r * 0.7, [[-0.8, -0.35], [0.8, -0.35], [0.8, 0.0], [-0.1, 0.0], [-0.25, 0.75], [-0.65, 0.75], [-0.5, 0.0], [-0.8, 0.0]], col)
			root.draw_string(ThemeDB.fallback_font, c + Vector2(0.3, 0.1) * r, "$", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 1.0), Color(0.4, 1, 0.4))
		"a_sleep":
			root.draw_rect(Rect2(c + Vector2(-0.9, 0.0) * r, Vector2(1.8, 0.45) * r), col)
			root.draw_rect(Rect2(c + Vector2(-0.9, -0.3) * r, Vector2(0.45, 0.3) * r), col)
			root.draw_string(ThemeDB.fallback_font, c + Vector2(0.1, -0.25) * r, "z", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.8), Color(0.7, 0.85, 1.0))
		"a_bus_sit":   # cadeira
			root.draw_rect(Rect2(c + Vector2(-0.5, 0.0) * r, Vector2(1.0, 0.18) * r), col)
			root.draw_rect(Rect2(c + Vector2(0.32, -0.75) * r, Vector2(0.18, 0.93) * r), col)
			root.draw_line(c + Vector2(-0.45, 0.18) * r, c + Vector2(-0.45, 0.75) * r, col, w * 1.3)
			root.draw_line(c + Vector2(0.42, 0.18) * r, c + Vector2(0.42, 0.75) * r, col, w * 1.3)
		"a_bus_stand": # seta para cima
			root.draw_line(c + Vector2(0, 0.7) * r, c + Vector2(0, -0.5) * r, col, w * 1.8)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.45, -0.15) * r, c + Vector2(0.45, -0.15) * r, c + Vector2(0, -0.8) * r]), col)
		"a_mission":   # play
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.45, -0.7) * r, c + Vector2(0.75, 0.0) * r, c + Vector2(-0.45, 0.7) * r]), Color(0.4, 1, 0.4))
		"a_race_menu": # bandeira quadriculada
			root.draw_line(c + Vector2(-0.6, -0.7) * r, c + Vector2(-0.6, 0.8) * r, col, w * 1.4)
			for yy in 3:
				for xx in 4:
					if (xx + yy) % 2 == 0:
						root.draw_rect(Rect2(c + Vector2(-0.55 + xx * 0.3, -0.7 + yy * 0.27) * r, Vector2(0.3, 0.27) * r), col)
			root.draw_rect(Rect2(c + Vector2(-0.55, -0.7) * r, Vector2(1.2, 0.81) * r), col, false, w)
		"a_roof_in":   # piscina (ondas) e $
			for k in 2:
				var pts := PackedVector2Array()
				for i in 9:
					pts.append(c + Vector2(-0.8 + i * 0.2, 0.1 + k * 0.35 + sin(i * 1.6) * 0.1) * r)
				root.draw_polyline(pts, Color(0.4, 0.8, 1.0), w * 1.4)
			root.draw_string(ThemeDB.fallback_font, c + Vector2(-0.25, -0.15) * r, "$", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.9), Color(0.4, 1, 0.4))
		"a_roof_out":  # seta para baixo
			root.draw_line(c + Vector2(0, -0.7) * r, c + Vector2(0, 0.6) * r, col, w * 1.8)
			root.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.45, 0.2) * r, c + Vector2(0.45, 0.2) * r, c + Vector2(0, 0.8) * r]), col)
		"a_tune":
			root.draw_line(c + Vector2(-0.7, 0.7) * r, c + Vector2(0.35, -0.35) * r, col, w * 1.8)
			root.draw_arc(c + Vector2(0.45, -0.45) * r, r * 0.35, -0.8, 3.9, 12, col, w * 1.4)
		"w_fist":
			root.draw_circle(c + Vector2(0, 0.1) * r, r * 0.55, col)
			for i in 4:
				root.draw_circle(c + Vector2(-0.4 + i * 0.27, -0.45) * r, r * 0.17, col)
		"w_pistol":
			_poly(c, r, [[-0.8, -0.35], [0.8, -0.35], [0.8, 0.0], [-0.1, 0.0], [-0.25, 0.75], [-0.65, 0.75], [-0.5, 0.0], [-0.8, 0.0]], col)
		"w_smg":
			_poly(c, r, [[-1.0, -0.3], [0.9, -0.3], [0.9, 0.05], [0.1, 0.05], [0.1, 0.8], [-0.15, 0.8], [-0.2, 0.05], [-0.5, 0.05], [-0.6, 0.55], [-0.85, 0.55], [-0.75, 0.05], [-1.0, 0.05]], col)
		"w_shotgun":
			_poly(c, r, [[-1.3, -0.1], [1.3, -0.25], [1.3, 0.0], [-0.5, 0.1], [-0.9, 0.45], [-1.3, 0.35]], col)
		"w_rifle":
			_poly(c, r, [[-1.3, -0.2], [1.3, -0.2], [1.3, 0.02], [0.2, 0.02], [0.3, 0.6], [0.05, 0.62], [-0.1, 0.05], [-0.55, 0.05], [-1.3, 0.4]], col)
		"w_sniper":
			_poly(c, r, [[-1.4, -0.1], [1.4, -0.1], [1.4, 0.05], [-0.5, 0.08], [-1.4, 0.4]], col)
			root.draw_rect(Rect2(c + Vector2(-0.4, -0.45) * r, Vector2(0.9, 0.25) * r), col)
		"w_rpg":
			root.draw_rect(Rect2(c + Vector2(-1.3, -0.18) * r, Vector2(2.1, 0.36) * r), col)
			_poly(c, r, [[0.8, -0.35], [1.4, 0.0], [0.8, 0.35]], col)
			root.draw_rect(Rect2(c + Vector2(-0.2, 0.15) * r, Vector2(0.2, 0.5) * r), col)
		"w_harpoon":
			root.draw_rect(Rect2(c + Vector2(-1.0, -0.12) * r, Vector2(1.2, 0.3) * r), col)
			root.draw_line(c + Vector2(0.2, -0.0) * r, c + Vector2(1.5, -0.0) * r, col, w * 0.7)
			_poly(c, r, [[1.5, -0.25], [2.0, 0.0], [1.5, 0.25]], col)
			root.draw_rect(Rect2(c + Vector2(-0.5, 0.15) * r, Vector2(0.2, 0.45) * r), col)
		"w_grenade":
			root.draw_circle(c + Vector2(0, 0.15) * r, r * 0.55, col)
			root.draw_rect(Rect2(c + Vector2(-0.2, -0.65) * r, Vector2(0.4, 0.3) * r), col)
			root.draw_arc(c + Vector2(0.35, -0.6) * r, r * 0.2, 0, TAU, 12, col, w * 0.6)
		"w_molotov":
			# garrafa com pano em chamas
			root.draw_rect(Rect2(c + Vector2(-0.35, -0.1) * r, Vector2(0.7, 0.85) * r), col)
			root.draw_rect(Rect2(c + Vector2(-0.14, -0.5) * r, Vector2(0.28, 0.42) * r), col)
			_poly(c, r, [[-0.25, -0.75], [0.0, -1.3], [0.25, -0.75]], Color(1.0, 0.55, 0.1))

func _poly(c: Vector2, r: float, pts: Array, col: Color) -> void:
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + Vector2(p[0], p[1]) * r * 0.75)
	root.draw_colored_polygon(out, col)

func _figure(c: Vector2, r: float, col: Color, w: float, hands: Array, feet: Array, lean: float) -> void:
	var head := c + Vector2(lean, -0.75) * r
	var neck := c + Vector2(lean * 0.8, -0.5) * r
	var hip := c + Vector2(0, 0.15) * r
	root.draw_circle(head, r * 0.2, col)
	root.draw_line(neck, hip, col, w * 1.3)
	for h in hands:
		var hp: Vector2 = c + Vector2(h.x, h.y) * r
		var el := (neck + hp) * 0.5 + Vector2(0, r * 0.1)
		root.draw_line(neck, el, col, w)
		root.draw_line(el, hp, col, w)
	for f in feet:
		var fp: Vector2 = c + Vector2(f.x, f.y) * r
		var kn := (hip + fp) * 0.5 + Vector2(r * 0.12 * signf(f.x), -r * 0.05)
		root.draw_line(hip, kn, col, w * 1.1)
		root.draw_line(kn, fp, col, w * 1.1)

func _car_icon(c: Vector2, r: float, col: Color, open_trunk: bool) -> void:
	var pts := PackedVector2Array([c + Vector2(-1.0, 0.3) * r, c + Vector2(-0.95, -0.05) * r, c + Vector2(-0.5, -0.12) * r, c + Vector2(-0.25, -0.55) * r, c + Vector2(0.35, -0.55) * r, c + Vector2(0.6, -0.12) * r, c + Vector2(1.0, -0.05) * r, c + Vector2(1.0, 0.3) * r])
	root.draw_colored_polygon(pts, col)
	root.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.18, -0.45) * r, c + Vector2(0.28, -0.45) * r, c + Vector2(0.45, -0.15) * r, c + Vector2(-0.35, -0.15) * r]), Color(0.2, 0.25, 0.3, 0.9))
	for x in [-0.55, 0.55]:
		root.draw_circle(c + Vector2(x, 0.32) * r, r * 0.22, Color(0.1, 0.1, 0.1))
		root.draw_circle(c + Vector2(x, 0.32) * r, r * 0.1, col)
	if open_trunk:
		root.draw_line(c + Vector2(-0.95, -0.05) * r, c + Vector2(-1.3, -0.6) * r, Color(1, 0.85, 0.3), maxf(2.0, r * 0.12))

func _draw_rating() -> void:
	var s := root.get_viewport_rect().size
	var c := Vector2(s.x * 0.5 + 230, s.y * 0.3)
	var a := clampf(rating_t, 0.0, 1.0)
	var r := 42.0
	var cols := {"star": Color(1, 0.82, 0.15), "smile": Color(0.35, 0.85, 0.35), "confused": Color(0.95, 0.65, 0.2), "angry": Color(0.9, 0.2, 0.15)}
	var col: Color = cols.get(rating_icon, Color.WHITE)
	col.a = a
	var dark := Color(0.08, 0.08, 0.08, a)
	root.draw_circle(c, r + 4, Color(0, 0, 0, 0.5 * a))
	if rating_icon == "star":
		var pts := PackedVector2Array()
		for k in 10:
			var ang := -PI * 0.5 + k * PI / 5.0
			var rr := r if k % 2 == 0 else r * 0.45
			pts.append(c + Vector2(cos(ang), sin(ang)) * rr)
		root.draw_colored_polygon(pts, col)
	else:
		root.draw_circle(c, r, col)
		for sx in [-1.0, 1.0]:
			root.draw_circle(c + Vector2(sx * r * 0.35, -r * 0.2), r * 0.1, dark)
		match rating_icon:
			"smile":
				root.draw_arc(c + Vector2(0, r * 0.05), r * 0.45, 0.25, PI - 0.25, 12, dark, 4.0)
			"confused":
				root.draw_line(c + Vector2(-r * 0.4, r * 0.4), c + Vector2(r * 0.4, r * 0.25), dark, 4.0)
			"angry":
				root.draw_arc(c + Vector2(0, r * 0.6), r * 0.4, PI + 0.4, TAU - 0.4, 12, dark, 4.0)
				for sx in [-1.0, 1.0]:
					root.draw_line(c + Vector2(sx * r * 0.55, -r * 0.45), c + Vector2(sx * r * 0.15, -r * 0.3), dark, 4.0)
	root.draw_string(ThemeDB.fallback_font, c + Vector2(-60, r + 26), {"star": "Excelente!", "smile": "Boa corrida", "confused": "Corrida ruim", "angry": "Péssima!"}.get(rating_icon, ""), HORIZONTAL_ALIGNMENT_CENTER, 120, 20, Color(1, 1, 1, a))

var _root_t := 0.0
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(_dt: float) -> void:
	if not prof_on:
		_process_body(_dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(_dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(_dt: float) -> void:
	_apply_alpha()
	rating_t = maxf(0.0, rating_t - _dt)
	_mm_t -= _dt
	if _mm_t <= 0.0 and mm_ctrl:
		_mm_t = 0.05
		_mm_refresh()
	var s := root.get_viewport_rect().size
	# morte/prisão: some o HUD inteiro, fica só a vinheta, o texto e o botão de renascer
	var dying := wasted != ""
	_vig.visible = dying or suffocate > 0.02
	_vig.modulate.a = 1.0 if dying else clampf(suffocate * 1.1, 0.0, 1.0)
	for ch in root.get_children():
		ch.visible = not map_full and (not dying or ch == big or ch == _vig) and (ch != _vig or dying or suffocate > 0.02)
	if dying:
		big.text = wasted
		big.position = Vector2(s.x * 0.5 - 500, s.y * 0.38)
		buttons.clear()
		root.queue_redraw()
		return
	if map_full:
		root.queue_redraw()
		return
	flash = maxf(0.0, flash - _dt)
	if flash <= 0.0:
		flash_col = Color(0.8, 0, 0)
	big.text = wasted
	big.position = Vector2(s.x * 0.5 - 500, s.y * 0.38)
	money.position = Vector2(s.x - 640, 6)
	stars.position = Vector2(s.x - 250, -6)      # Lote 45: estrelas no canto (antes ficavam por cima da caixa da arma)
	var mgm := mode == "mg"
	for nd in [money, stars, clock, speed, mm_group]:
		nd.visible = not mgm
	hint.position = Vector2(s.x * 0.5 - 350, 70)
	# Lote 46: informações da missão/racha ACIMA da fileira de botões de baixo (antes ficavam atrás deles)
	var kk: float = s.y / 720.0
	mlabel.position = Vector2(s.x * 0.5 - 350, s.y - (128.0 + 62.0) * kk)
	var tt := ""
	if mission_timer > 0.0:
		tt = "   ⏱ %d:%02d" % [int(mission_timer) / 60, int(mission_timer) % 60]
	mlabel.text = mission_text + tt
	mlabel.visible = mlabel.text != "" and mode != "mg"
	_banner.position = Vector2(s.x * 0.5 - 500, s.y * 0.26)
	_alert_t -= _dt
	_alert.visible = _alert_t > 0.0
	_alert.size = Vector2(minf(760.0, s.x * 0.62), 34)
	var ay := 104.0
	var mn2 = get_parent()
	if mn2 and mn2.get("voices") != null and mn2.voices and mn2.voices._radio_show > 0.0:
		ay = 182.0          # embaixo da legenda do rádio da polícia
	_alert.position = Vector2(s.x * 0.5 - _alert.size.x * 0.5, ay)
	_alert.modulate.a = clampf(_alert_t / 0.4, 0.0, 1.0)
	_banner_t -= _dt
	_banner.visible = _banner_t > 0.0
	stars.modulate.a = (0.25 if int(Time.get_ticks_msec() / 300) % 2 == 0 else 1.0) if stars_blink else 1.0
	# OTIMIZAÇÃO: os botões/ícones vetoriais são redesenhados a 20 Hz (e na hora em cada toque)
	_root_t -= _dt
	if _root_t <= 0.0:
		_root_t = 0.05
		root.queue_redraw()

## refaz a textura do minimapa: só a área do círculo (+ margem para o selo de pausa e ícones)
func _mm_refresh() -> void:
	var c := mm_center()
	var r := mm_radius() + 34.0
	var o := (c - Vector2(r, r)).floor()
	var sz := Vector2i(int(ceil(r * 2.0)) + 2, int(ceil(r * 2.0)) + 2)
	if mm_vp.size != sz:
		mm_vp.size = sz
	mm_ctrl.position = -o
	mm_ctrl.size = root.get_viewport_rect().size
	mm_group.position = o
	mm_group.size = Vector2(sz)
	mm_ctrl.queue_redraw()
	mm_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func take_cam_drag() -> Vector2:
	var d := cam_drag
	cam_drag = Vector2.ZERO
	return d

func _draw_bars(s: Vector2) -> void:
	var r := Rect2(s.x - 320, 160, 304, 18)
	root.draw_rect(r, Color(0, 0, 0, 0.45))
	root.draw_rect(Rect2(r.position + Vector2(3, 3), Vector2((r.size.x - 6) * clampf(hp / 100.0, 0.0, 1.0), r.size.y - 6)), Color(0.85, 0.12, 0.12))
	if stamina >= 0.0:
		var rs := Rect2(s.x - 320, 204 if breath >= 0.0 else 192, 304, 10)
		root.draw_rect(rs, Color(0, 0, 0, 0.45))
		root.draw_rect(Rect2(rs.position + Vector2(3, 2), Vector2((rs.size.x - 6) * clampf(stamina, 0.0, 1.0), rs.size.y - 4)), Color(1.0, 0.82, 0.2) if stamina > 0.2 else Color(1.0, 0.45, 0.15))
	if breath >= 0.0:
		var rb := Rect2(s.x - 320, 192, 304, 10)
		root.draw_rect(rb, Color(0, 0, 0, 0.45))
		root.draw_rect(Rect2(rb.position + Vector2(3, 2), Vector2((rb.size.x - 6) * clampf(breath / 100.0, 0.0, 1.0), rb.size.y - 4)), Color(0.35, 0.8, 1.0))
	if armor > 0.0:
		var ra := Rect2(s.x - 320, 180, 304, 10)
		root.draw_rect(ra, Color(0, 0, 0, 0.45))
		root.draw_rect(Rect2(ra.position + Vector2(3, 2), Vector2((ra.size.x - 6) * clampf(armor / 100.0, 0.0, 1.0), ra.size.y - 4)), Color(0.75, 0.85, 0.95))

## minimapa redondo (gira com a câmera), ruas da grade, jogador e polícia
func _draw_minimap() -> void:
	var C := mm_center()
	var R := mm_radius()
	var sc := R / 90.0
	root.draw_circle(C, R + 4, Color(0, 0, 0, 0.6))
	root.draw_circle(C, R, Color(0.12, 0.33, 0.5))
	var f := Vector2(sin(map_yaw), cos(map_yaw))
	var rt := Vector2(-f.y, f.x)
	var tr := func(w: Vector3) -> Vector2:
		var rel := Vector2(w.x - map_player.x, w.z - map_player.z)
		return C + Vector2(rel.dot(rt), -rel.dot(f)) * sc
	# terra (recortada no círculo): costão, grama e areia da praia
	var circ := PackedVector2Array()
	for i in 40:
		circ.append(C + Vector2(cos(i * TAU / 40.0), sin(i * TAU / 40.0)) * R)
	var lands: Array = []
	for r in preload("res://scripts/world2.gd").land_rects():
		lands.append([r.grow(6.0), Color(0.78, 0.7, 0.5)])
	for r in preload("res://scripts/world2.gd").land_rects():
		lands.append([r, Color(0.24, 0.33, 0.22)])
	lands.append([beach, Color(0.78, 0.7, 0.5)])
	for L in lands:
		var r2: Rect2 = L[0]
		var poly := PackedVector2Array([tr.call(Vector3(r2.position.x, 0, r2.position.y)), tr.call(Vector3(r2.end.x, 0, r2.position.y)), tr.call(Vector3(r2.end.x, 0, r2.end.y)), tr.call(Vector3(r2.position.x, 0, r2.end.y))])
		for cp in Geometry2D.intersect_polygons(poly, circ):
			if cp.size() >= 3:
				root.draw_colored_polygon(cp, L[1])
	var rw := 90.0
	for c in map_roads:
		for axis in 2:
			var d: float = c - (map_player.x if axis == 0 else map_player.z)
			if absf(d) >= rw:
				continue
			var h := sqrt(rw * rw - d * d)
			var a: Vector3
			var b: Vector3
			# só dentro da grade da cidade (antes as ruas continuavam como linhas retas pelo mar)
			if axis == 0:
				a = Vector3(c, 0, maxf(map_player.z - h, -map_ext))
				b = Vector3(c, 0, minf(map_player.z + h, map_ext))
				if a.z >= b.z:
					continue
			else:
				a = Vector3(maxf(map_player.x - h, -map_ext), 0, c)
				b = Vector3(minf(map_player.x + h, map_ext), 0, c)
				if a.x >= b.x:
					continue
			root.draw_line(tr.call(a), tr.call(b), Color(0.16, 0.16, 0.18), map_roadw * sc)
	for er in map_extra:
		var ea: Vector2 = tr.call(er[0])
		var eb: Vector2 = tr.call(er[1])
		if Geometry2D.segment_intersects_circle(ea, eb, C, R) >= 0.0 or ea.distance_to(C) < R or eb.distance_to(C) < R:
			# corta o segmento no círculo
			var d := eb - ea
			var t0 := 0.0
			var t1 := 1.0
			var cuts := []
			for t in 21:
				var tt := t / 20.0
				cuts.append((ea + d * tt).distance_to(C) < R - 1.0)
			var a2 := -1
			for t in 21:
				if cuts[t] and a2 < 0:
					a2 = t
				if (not cuts[t] or t == 20) and a2 >= 0:
					var b2 := t if cuts[t] else t - 1
					root.draw_line(ea + d * (a2 / 20.0), ea + d * (b2 / 20.0), er[3], maxf(2.0, er[2] * sc))
					a2 = -1
	if map_runway.size.x > 0.0:
		var rw2 := map_runway
		var rp := PackedVector2Array([tr.call(Vector3(rw2.position.x, 0, rw2.position.y)), tr.call(Vector3(rw2.end.x, 0, rw2.position.y)), tr.call(Vector3(rw2.end.x, 0, rw2.end.y)), tr.call(Vector3(rw2.position.x, 0, rw2.end.y))])
		for cp in Geometry2D.intersect_polygons(rp, circ):
			if cp.size() >= 3:
				root.draw_colored_polygon(cp, Color(0.2, 0.2, 0.22))
	for hp in map_houses:
		var c0: Vector2 = hp[0]
		if absf(c0.x - map_player.x) > 95.0 or absf(c0.y - map_player.z) > 95.0:
			continue
		var poly := PackedVector2Array()
		for v2 in hp:
			poly.append(tr.call(Vector3(v2.x, 0, v2.y)))
		for cp in Geometry2D.intersect_polygons(poly, circ):
			if cp.size() >= 3:
				root.draw_colored_polygon(cp, Color(0.72, 0.66, 0.58))
	for z in zones:
		var zc: Vector2 = tr.call(z.pos)
		var zr: float = z.r * sc
		if zc.distance_to(C) > R + zr:
			continue
		var zp := PackedVector2Array()
		for i in 32:
			zp.append(zc + Vector2(cos(i * TAU / 32.0), sin(i * TAU / 32.0)) * zr)
		for cp in Geometry2D.intersect_polygons(zp, circ):
			if cp.size() >= 3:
				root.draw_colored_polygon(cp, z.col)
		if z.get("ring", false):
			var oc := Color(z.col.r, z.col.g, z.col.b, 0.95)
			var prev := Vector2.INF
			for i in 33:
				var q: Vector2 = zc + Vector2(cos(i * TAU / 32.0), sin(i * TAU / 32.0)) * zr
				if prev != Vector2.INF and q.distance_to(C) < R and prev.distance_to(C) < R:
					root.draw_line(prev, q, oc, 2.5)
				prev = q
	if map_route.size() > 1:
		var pts := PackedVector2Array()
		for q in map_route:
			pts.append(tr.call(q))
		var clip := PackedVector2Array()
		for i in pts.size():
			if pts[i].distance_to(C) < R - 2:
				clip.append(pts[i])
			elif clip.size() > 0:
				clip.append(C + (pts[i] - C).limit_length(R - 2))
				break
		if clip.size() > 1:
			root.draw_polyline(clip, Color(0.75, 0.3, 1.0, 0.95), 5.0)
	if map_waypoint != Vector3.INF:
		var wp: Vector2 = tr.call(map_waypoint)
		if wp.distance_to(C) > R - 8:
			wp = C + (wp - C).normalized() * (R - 8)
		_pin(wp, 1.0)
	for pq in map_pois:
		var pw: Vector2 = tr.call(pq)
		if pw.distance_to(C) > R - 8:
			pw = C + (pw - C).normalized() * (R - 8)
		_poi_icon(pw, 0.9)
	for bl in map_blips:
		var bp: Vector2 = tr.call(bl.pos)
		# lugares fixos (lojas, missões, hospital...) e polícia só aparecem quando estão dentro do minimapa;
		# na borda (apontando a direção) só o objetivo atual: alvo, passageiro, ponto da corrida
		var edge: bool = (not bl.has("icon") or bl.icon == "cp") and not bl.get("near", false)
		if not edge and bp.distance_to(C) > R - 7:
			continue
		if bp.distance_to(C) > R - 7:
			bp = C + (bp - C).normalized() * (R - 7)
		if bl.has("next"):
			bl = bl.duplicate()
			bl.dir2 = (tr.call(bl.next) - tr.call(bl.pos)).normalized()
		_blip(bp, bl, 1.0)
	if map_police != Vector3.INF:
		var pp: Vector2 = tr.call(map_police)
		if pp.distance_to(C) < R - 6:
			root.draw_circle(pp, 6, Color(0.2, 0.45, 1.0) if int(Time.get_ticks_msec() / 250) % 2 == 0 else Color(1, 0.15, 0.15))
	# seta do jogador (sempre para cima, o mapa gira)
	root.draw_colored_polygon(PackedVector2Array([C + Vector2(0, -11), C + Vector2(8, 8), C + Vector2(0, 3), C + Vector2(-8, 8)]), Color(1, 1, 1))
	root.draw_arc(C, R, 0, TAU, 64, Color(1, 1, 1, 0.8), 3.0)

func _poi_icon(p: Vector2, k: float) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + i * PI / 5.0
		pts.append(p + Vector2(cos(a), sin(a)) * (11.0 if i % 2 == 0 else 4.8) * k)
	root.draw_circle(p, 12.5 * k, Color(0, 0, 0, 0.75))
	root.draw_colored_polygon(pts, Color(1.0, 0.85, 0.15))

func _pin(p: Vector2, k: float) -> void:
	root.draw_circle(p + Vector2(0, -12) * k, 8.0 * k, Color(0.75, 0.3, 1.0))
	root.draw_colored_polygon(PackedVector2Array([p, p + Vector2(-6, -9) * k, p + Vector2(6, -9) * k]), Color(0.75, 0.3, 1.0))
	root.draw_circle(p + Vector2(0, -12) * k, 3.5 * k, Color(1, 1, 1))

# ---------------------------------------------------------------- mapa em tela cheia
var _mf_open_ms := 0
func open_map() -> void:
	map_full = true
	_mf_open_ms = Time.get_ticks_msec()
	_mf_touch.clear()
	_mf_btn_down = ""
	_mf_drag = -1
	map_pan = Vector2(map_player.x, map_player.z)
	map_zoom = 1.0
	get_tree().paused = true
	root.queue_redraw()

var map_back := Callable()     # fechar o mapa volta para cá (a pausa)
func close_map() -> void:
	map_full = false
	_mf_drag = -1
	get_tree().paused = false
	root.queue_redraw()
	if map_back.is_valid():
		var cb := map_back
		map_back = Callable()
		cb.call()

var _mf_area := Rect2()        # vazio = tela inteira; senão, a prévia do mapa na pausa
func _mf_view() -> Rect2:
	return _mf_area if _mf_area.size.x > 0.0 else Rect2(Vector2.ZERO, root.get_viewport_rect().size)

func _mf_scale() -> float:
	var s := root.get_viewport_rect().size
	return minf(s.x / 1150.0, s.y / 1250.0) * map_zoom

func _mf_to_screen(w: Vector3) -> Vector2:
	var v := _mf_view()
	return v.position + v.size * 0.5 + (Vector2(w.x, w.z) - map_pan) * _mf_scale()

func _mf_to_world(p: Vector2) -> Vector3:
	var v := _mf_view()
	var q := (p - v.position - v.size * 0.5) / _mf_scale() + map_pan
	return Vector3(q.x, 0, q.y)

## prévia do mapa inteiro (pausa): desenha num Control qualquer, dentro de `area`
func draw_map_preview(ctrl: Control, area: Rect2) -> void:
	var r0 := root
	var pan0 := map_pan
	var zoom0 := map_zoom
	root = ctrl
	var bb := Rect2()
	var first := true
	for r in preload("res://scripts/world2.gd").land_rects():
		bb = r if first else bb.merge(r)
		first = false
	bb = bb.grow(30.0)
	_mf_area = area
	map_pan = bb.get_center()
	var fit := minf(area.size.x / bb.size.x, area.size.y / bb.size.y)
	var s := r0.get_viewport_rect().size
	map_zoom = fit / minf(s.x / 1150.0, s.y / 1250.0)
	_draw_full_map(false)
	_mf_area = Rect2()
	map_pan = pan0
	map_zoom = zoom0
	root = r0

func _mf_buttons() -> Dictionary:
	var s := root.get_viewport_rect().size
	return {"close": Rect2(s.x - 90, 20, 70, 70), "zin": Rect2(s.x - 90, 110, 70, 70), "zout": Rect2(s.x - 90, 190, 70, 70), "clear": Rect2(s.x - 90, 270, 70, 70), "poi": Rect2(s.x - 90, 350, 70, 70)}

func _map_input(e: InputEvent) -> void:
	var pos := Vector2.ZERO
	var pressed := false
	var released := false
	var idx := 0
	# o toque do celular também gera eventos de mouse emulados: ignorados (senão cada toque contava 2 vezes)
	if (e is InputEventMouseButton or e is InputEventMouseMotion) and e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if e is InputEventScreenTouch:
		pos = e.position
		idx = e.index
		pressed = e.pressed
		released = not e.pressed
		if pressed:
			_mf_touch[idx] = pos
		else:
			_mf_touch.erase(idx)
		_mf_pinch = 0.0
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		pos = e.position
		pressed = e.pressed
		released = not e.pressed
		idx = 99
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom_at(1.2 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2, e.position)
		return
	elif e is InputEventScreenDrag:
		_mf_touch[e.index] = e.position
		if _mf_touch.size() >= 2:
			# pinça: zoom pela distância entre os 2 dedos, em volta do ponto do meio
			var ks: Array = _mf_touch.keys()
			var a0: Vector2 = _mf_touch[ks[0]]
			var a1: Vector2 = _mf_touch[ks[1]]
			var dd := a0.distance_to(a1)
			if _mf_pinch > 10.0:
				_zoom_at(dd / _mf_pinch, (a0 + a1) * 0.5)
			_mf_pinch = dd
			_mf_moved = 999.0          # pinça não marca ponto ao soltar
			return
		if _mf_drag >= 0 and e.index == _mf_drag:
			map_pan -= e.relative / _mf_scale()
			_mf_moved += e.relative.length()
			root.queue_redraw()
		return
	elif e is InputEventMouseMotion:
		if _mf_drag == 99:
			map_pan -= e.relative / _mf_scale()
			_mf_moved += e.relative.length()
			root.queue_redraw()
		return
	elif e is InputEventMagnifyGesture:
		_zoom_at(e.factor, e.position)
		return
	else:
		return
	var btns := _mf_buttons()
	# (Lote 63) o toque que ABRIU o mapa (na prévia da pausa / minimapa) chegava aqui também e,
	# ao soltar, marcava um ponto sozinho: toques que começam até 0,35 s depois de abrir são ignorados
	if pressed and Time.get_ticks_msec() - _mf_open_ms < 350:
		_mf_touch.erase(idx)
		_mf_drag = -1
		return
	if pressed:
		if _mf_touch.size() >= 2:
			_mf_drag = -1
			_mf_moved = 999.0
			return
		for k in btns:
			if btns[k].has_point(pos):
				_mf_btn_down = k       # age ao SOLTAR: o X fechava no toque e o soltar caía no "VISUALIZAR MAPA" da pausa (reabria)
				return
		_mf_btn_down = ""
		_mf_drag = idx
		_mf_last = pos
		_mf_moved = 0.0
	elif released:
		if _mf_btn_down != "":
			var k := _mf_btn_down
			_mf_btn_down = ""
			if btns[k].has_point(pos):
				match k:
					"close":
						_mf_closed_ms = Time.get_ticks_msec()
						close_map()
						return
					"zin": _zoom_at(1.4, _mf_view().get_center())
					"zout": _zoom_at(1.0 / 1.4, _mf_view().get_center())
					"clear":
						map_waypoint = Vector3.INF
						map_pois.clear()
					"poi": poi_mode = not poi_mode
			root.queue_redraw()
			return
		if idx != _mf_drag:
			return
		_mf_drag = -1
		if _mf_moved < 12.0:
			_map_tap(pos)
		root.queue_redraw()

func _zoom_at(f: float, at: Vector2) -> void:
	var w0 := _mf_to_world(at)
	map_zoom = clampf(map_zoom * f, 0.5, 8.0)
	var w1 := _mf_to_world(at)
	map_pan += Vector2(w0.x - w1.x, w0.z - w1.z)
	root.queue_redraw()

## toque curto no mapa: em cima de uma marca = remove; senão marca destino (ou ponto de interesse)
func _map_tap(pos: Vector2) -> void:
	for i in range(map_pois.size() - 1, -1, -1):
		if _mf_to_screen(map_pois[i]).distance_to(pos) < 34.0:
			map_pois.remove_at(i)
			return
	if map_waypoint != Vector3.INF and _mf_to_screen(map_waypoint).distance_to(pos + Vector2(0, 14)) < 36.0:
		map_waypoint = Vector3.INF
		return
	var w := _mf_to_world(pos)
	if poi_mode:
		if map_pois.size() >= 30:
			map_pois.pop_front()
		map_pois.append(w)
	else:
		map_waypoint = w

func _draw_full_map(full := true) -> void:
	var s := root.get_viewport_rect().size
	var sc := _mf_scale()
	root.draw_rect(_mf_view(), Color(0.1, 0.32, 0.5))
	var rects: Array = preload("res://scripts/world2.gd").land_rects()
	for r in rects:
		var i0 := _mf_to_screen(Vector3(r.position.x, 0, r.position.y))
		root.draw_rect(Rect2(i0 - Vector2(6, 6) * sc, (r.size + Vector2(12, 12)) * sc), Color(0.78, 0.7, 0.5))
	for r in rects:
		root.draw_rect(Rect2(_mf_to_screen(Vector3(r.position.x, 0, r.position.y)), r.size * sc), Color(0.26, 0.4, 0.24))
	var b0 := _mf_to_screen(Vector3(beach.position.x, 0, beach.position.y))
	root.draw_rect(Rect2(b0, beach.size * sc), Color(0.82, 0.74, 0.52))
	for er in map_extra:
		root.draw_line(_mf_to_screen(er[0]), _mf_to_screen(er[1]), er[3], maxf(2.0, er[2] * sc))
	# aeroporto
	var a0 := _mf_to_screen(Vector3(map_runway.position.x, 0, map_runway.position.y))
	root.draw_rect(Rect2(a0, map_runway.size * sc), Color(0.2, 0.2, 0.22))
	# quadras e ruas
	var e0 := _mf_to_screen(Vector3(-map_ext, 0, -map_ext))
	root.draw_rect(Rect2(e0, Vector2(map_ext, map_ext) * 2.0 * sc), Color(0.55, 0.55, 0.52))
	for c in map_roads:
		root.draw_line(_mf_to_screen(Vector3(c, 0, -map_ext)), _mf_to_screen(Vector3(c, 0, map_ext)), Color(0.16, 0.16, 0.18), map_roadw * sc)
		root.draw_line(_mf_to_screen(Vector3(-map_ext, 0, c)), _mf_to_screen(Vector3(map_ext, 0, c)), Color(0.16, 0.16, 0.18), map_roadw * sc)
	for hp in map_houses:
		var poly2 := PackedVector2Array()
		for v2 in hp:
			poly2.append(_mf_to_screen(Vector3(v2.x, 0, v2.y)))
		root.draw_colored_polygon(poly2, Color(0.72, 0.66, 0.58))
	for z in zones:
		var zc := _mf_to_screen(z.pos)
		var zr: float = z.r * sc
		root.draw_circle(zc, zr, z.col)
		root.draw_arc(zc, zr, 0, TAU, 48, Color(z.col.r, z.col.g, z.col.b, 0.95), 2.5)
	if map_route.size() > 1:
		var pts := PackedVector2Array()
		for q in map_route:
			pts.append(_mf_to_screen(q))
		root.draw_polyline(pts, Color(0.75, 0.3, 1.0, 0.95), 6.0)
	var font := ThemeDB.fallback_font
	for bl in map_blips:
		if bl.get("near", false) and Vector2(bl.pos.x - map_player.x, bl.pos.z - map_player.z).length() > 140.0:
			continue
		var bp := _mf_to_screen(bl.pos)
		if bl.has("next"):
			bl = bl.duplicate()
			bl.dir2 = (_mf_to_screen(bl.next) - bp).normalized()
		_blip(bp, bl, 1.5 if full else 0.95)
	if map_waypoint != Vector3.INF:
		_pin(_mf_to_screen(map_waypoint), 1.6)
	for pq in map_pois:
		_poi_icon(_mf_to_screen(pq), 1.5)
	var pp := _mf_to_screen(map_player)
	var f := Vector2(sin(map_yaw), cos(map_yaw))
	var rt := Vector2(-f.y, f.x)
	# seta do jogador apontando para onde a câmera olha (mapa fixo, norte para cima)
	var fw := Vector2(f.x, f.y).normalized()
	var sd := Vector2(-fw.y, fw.x)
	root.draw_colored_polygon(PackedVector2Array([pp + fw * 16, pp - fw * 10 + sd * 10, pp - fw * 4, pp - fw * 10 - sd * 10]), Color(1, 1, 1))
	if not full:
		return
	root.draw_string(font, Vector2(24, 44), ("PONTO DE INTERESSE: toque para marcar" if poi_mode else "MAPA  ·  toque para marcar o destino") + "  ·  toque na marca para remover  ·  2 dedos = zoom", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1, 0.85, 0.2) if poi_mode else Color(1, 1, 1))
	var names := {"close": "X", "zin": "+", "zout": "−", "clear": "⌫", "poi": ""}
	for k in _mf_buttons():
		var r: Rect2 = _mf_buttons()[k]
		var on: bool = k == "poi" and poi_mode
		root.draw_circle(r.get_center(), 34, Color(0.55, 0.42, 0.0, 0.85) if on else Color(0, 0, 0, 0.55))
		root.draw_arc(r.get_center(), 34, 0, TAU, 32, Color(1, 0.85, 0.2) if on else Color(1, 1, 1, 0.8), 2.5)
		if k == "poi":
			_poi_icon(r.get_center(), 1.5)
		else:
			root.draw_string(font, r.position + Vector2(0, 48), names[k], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 36, Color(1, 1, 1))
	# legenda
	var ly := s.y - 120.0
	for lg in [[Color(1, 0.85, 0.2), "Missão / passageiro"], [Color(0.3, 1, 0.4), "Lojas"], [Color(0.75, 0.3, 1.0), "Seu ponto e rota"], [Color(0.2, 0.45, 1.0), "Polícia"]]:
		root.draw_circle(Vector2(36, ly), 8, lg[0])
		root.draw_string(font, Vector2(54, ly + 7), lg[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1))
		ly += 26.0

## símbolo no minimapa/mapa: fundo colorido + desenho do tipo (viaturas, exército, lojas, casa, etc.)
## caveira (procurado pela gangue): crânio, olhos, nariz e dentes
func _skull(c: Vector2, r: float, col: Color, filled: bool) -> void:
	var dark := Color(0, 0, 0, 0.85)
	if not filled:
		root.draw_arc(c + Vector2(0, -r * 0.15), r * 0.8, 0, TAU, 20, Color(1, 1, 1, 0.45), 2.0)
		return
	root.draw_circle(c + Vector2(0, -r * 0.15), r * 0.82, dark)
	root.draw_circle(c + Vector2(0, -r * 0.15), r * 0.72, col)
	root.draw_rect(Rect2(c + Vector2(-r * 0.42, r * 0.3), Vector2(r * 0.84, r * 0.45)), col)
	for sx in [-1.0, 1.0]:
		root.draw_circle(c + Vector2(r * 0.3 * sx, -r * 0.15), r * 0.2, dark)
	root.draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.05), c + Vector2(-r * 0.1, r * 0.25), c + Vector2(r * 0.1, r * 0.25)]), dark)
	for i in 3:
		root.draw_line(c + Vector2(-r * 0.2 + i * r * 0.2, r * 0.42), c + Vector2(-r * 0.2 + i * r * 0.2, r * 0.75), dark, 1.5)

func _blip(p: Vector2, bl: Dictionary, k: float) -> void:
	var ic: String = bl.get("icon", "")
	var col: Color = bl.col
	if ic == "cp":
		# ponto da corrida com seta apontando para o próximo ponto
		var rr := 9.0 * k
		root.draw_circle(p, rr + 1.5, Color(0, 0, 0, 0.8))
		root.draw_circle(p, rr, col)
		var d: Vector2 = bl.get("dir2", Vector2.UP)
		var sd := Vector2(-d.y, d.x)
		root.draw_colored_polygon(PackedVector2Array([p + d * rr * 0.75, p - d * rr * 0.45 + sd * rr * 0.55, p - d * rr * 0.15, p - d * rr * 0.45 - sd * rr * 0.55]), Color(1, 1, 1))
		return
	if ic == "loot":
		root.draw_rect(Rect2(p - Vector2(6, 5) * k, Vector2(12, 10) * k), Color(0, 0, 0, 0.8))
		root.draw_rect(Rect2(p - Vector2(5, 4) * k, Vector2(10, 8) * k), col)
		return
	if ic == "":
		root.draw_circle(p, 6.0 * k, Color(0, 0, 0, 0.7))
		root.draw_circle(p, 4.5 * k, col)
		return
	var r := 8.0 * k
	root.draw_circle(p, r + 1.5, Color(0, 0, 0, 0.75))
	root.draw_circle(p, r, col)
	var w := Color(1, 1, 1)
	var lw := maxf(1.2, 1.4 * k)
	match ic:
		"pcar", "armored":
			root.draw_rect(Rect2(p + Vector2(-0.7, -0.25) * r, Vector2(1.4, 0.55) * r), w)
			root.draw_rect(Rect2(p + Vector2(-0.35, -0.55) * r, Vector2(0.7, 0.32) * r), w)
			if ic == "armored":
				root.draw_rect(Rect2(p + Vector2(-0.7, -0.25) * r, Vector2(1.4, 0.55) * r), Color(0.1, 0.1, 0.1), false, lw)
		"pmoto":
			root.draw_circle(p + Vector2(-0.45, 0.25) * r, r * 0.25, w)
			root.draw_circle(p + Vector2(0.45, 0.25) * r, r * 0.25, w)
			root.draw_line(p + Vector2(-0.45, 0.2) * r, p + Vector2(0.3, -0.35) * r, w, lw)
		"pvan":
			root.draw_rect(Rect2(p + Vector2(-0.75, -0.5) * r, Vector2(1.5, 0.85) * r), w)
		"pboat":
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(-0.8, -0.1) * r, p + Vector2(0.8, -0.1) * r, p + Vector2(0.5, 0.45) * r, p + Vector2(-0.6, 0.45) * r]), w)
			root.draw_rect(Rect2(p + Vector2(-0.3, -0.55) * r, Vector2(0.5, 0.45) * r), w)
		"pheli":
			root.draw_circle(p, r * 0.32, w)
			root.draw_line(p + Vector2(-0.8, -0.45) * r, p + Vector2(0.8, -0.45) * r, w, lw)
			root.draw_line(p, p + Vector2(0.75, 0.2) * r, w, lw)
		"tank":
			root.draw_rect(Rect2(p + Vector2(-0.7, -0.1) * r, Vector2(1.4, 0.5) * r), w)
			root.draw_rect(Rect2(p + Vector2(-0.3, -0.4) * r, Vector2(0.6, 0.32) * r), w)
			root.draw_line(p + Vector2(0.2, -0.28) * r, p + Vector2(0.85, -0.45) * r, w, lw)
		"jet":
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -0.85) * r, p + Vector2(0.75, 0.55) * r, p + Vector2(0, 0.25) * r, p + Vector2(-0.75, 0.55) * r]), w)
		"cop":
			root.draw_circle(p + Vector2(0, -0.4) * r, r * 0.22, w)
			root.draw_rect(Rect2(p + Vector2(-0.25, -0.15) * r, Vector2(0.5, 0.7) * r), w)
		"guns":
			_poly(p, r * 0.55, [[-0.8, -0.35], [0.8, -0.35], [0.8, 0.0], [-0.1, 0.0], [-0.25, 0.75], [-0.65, 0.75], [-0.5, 0.0], [-0.8, 0.0]], w)
		"cars":
			_car_icon(p, r * 0.62, w, false)
		"clothes":
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(-0.35, -0.6) * r, p + Vector2(0.35, -0.6) * r, p + Vector2(0.8, -0.25) * r, p + Vector2(0.45, 0.0) * r, p + Vector2(0.4, 0.65) * r, p + Vector2(-0.4, 0.65) * r, p + Vector2(-0.45, 0.0) * r, p + Vector2(-0.8, -0.25) * r]), w)
		"food":
			root.draw_arc(p + Vector2(0, 0.05) * r, r * 0.55, PI, TAU, 10, w, lw * 1.6)
			root.draw_rect(Rect2(p + Vector2(-0.6, 0.15) * r, Vector2(1.2, 0.22) * r), w)
			root.draw_rect(Rect2(p + Vector2(-0.6, 0.45) * r, Vector2(1.2, 0.18) * r), w)
		"shop24":
			root.draw_string(ThemeDB.fallback_font, p + Vector2(-0.75, 0.38) * r, "24", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 1.1), w)
		"gas":       # bomba de combustível
			root.draw_rect(Rect2(p + Vector2(-0.5, -0.6) * r, Vector2(0.7, 1.2) * r), w)
			root.draw_line(p + Vector2(0.2, -0.3) * r, p + Vector2(0.6, -0.1) * r, w, lw * 1.2)
			root.draw_line(p + Vector2(0.6, -0.1) * r, p + Vector2(0.6, 0.4) * r, w, lw * 1.2)
		"gym":       # haltere
			root.draw_line(p + Vector2(-0.5, 0) * r, p + Vector2(0.5, 0) * r, w, lw * 1.5)
			root.draw_rect(Rect2(p + Vector2(-0.75, -0.4) * r, Vector2(0.3, 0.8) * r), w)
			root.draw_rect(Rect2(p + Vector2(0.45, -0.4) * r, Vector2(0.3, 0.8) * r), w)
		"court":     # bola de basquete
			root.draw_arc(p, r * 0.7, 0, TAU, 14, w, lw)
			root.draw_line(p + Vector2(-0.7, 0) * r, p + Vector2(0.7, 0) * r, w, lw)
			root.draw_line(p + Vector2(0, -0.7) * r, p + Vector2(0, 0.7) * r, w, lw)
		"bowl":      # pino de boliche
			root.draw_circle(p + Vector2(0, -0.45) * r, r * 0.22, w)
			root.draw_circle(p + Vector2(0, 0.25) * r, r * 0.4, w)
			root.draw_rect(Rect2(p + Vector2(-0.12, -0.35) * r, Vector2(0.24, 0.4) * r), w)
		"goal":      # gol
			root.draw_line(p + Vector2(-0.8, 0.6) * r, p + Vector2(-0.8, -0.5) * r, w, lw * 1.3)
			root.draw_line(p + Vector2(-0.8, -0.5) * r, p + Vector2(0.8, -0.5) * r, w, lw * 1.3)
			root.draw_line(p + Vector2(0.8, -0.5) * r, p + Vector2(0.8, 0.6) * r, w, lw * 1.3)
			root.draw_circle(p + Vector2(0, 0.35) * r, r * 0.22, w)
		"fish":      # peixe
			root.draw_circle(p + Vector2(-0.15, 0) * r, r * 0.45, w)
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(0.2, 0) * r, p + Vector2(0.8, -0.45) * r, p + Vector2(0.8, 0.45) * r]), w)
		"jetski":    # jet ski (bandeira de chegada)
			root.draw_line(p + Vector2(-0.5, 0.8) * r, p + Vector2(-0.5, -0.7) * r, w, lw * 1.2)
			root.draw_rect(Rect2(p + Vector2(-0.5, -0.7) * r, Vector2(1.1, 0.7) * r), w)
		"arcade":    # controle
			root.draw_rect(Rect2(p + Vector2(-0.7, -0.35) * r, Vector2(1.4, 0.7) * r), w)
		"train":     # trem de frente
			root.draw_rect(Rect2(p + Vector2(-0.55, -0.65) * r, Vector2(1.1, 1.1) * r), w)
			root.draw_line(p + Vector2(-0.4, 0.75) * r, p + Vector2(-0.6, 0.95) * r, w, lw)
			root.draw_line(p + Vector2(0.4, 0.75) * r, p + Vector2(0.6, 0.95) * r, w, lw)
		"mall":     # sacola de compras
			root.draw_rect(Rect2(p + Vector2(-0.55, -0.25) * r, Vector2(1.1, 0.95) * r), w)
			root.draw_arc(p + Vector2(0, -0.25) * r, r * 0.3, PI, TAU, 10, w, lw)
		"club":
			root.draw_circle(p + Vector2(-0.3, 0.45) * r, r * 0.28, w)
			root.draw_line(p + Vector2(-0.05, 0.45) * r, p + Vector2(-0.05, -0.65) * r, w, lw * 1.3)
			root.draw_line(p + Vector2(-0.05, -0.65) * r, p + Vector2(0.55, -0.35) * r, w, lw * 1.3)
		"tuning":
			root.draw_line(p + Vector2(-0.6, 0.6) * r, p + Vector2(0.3, -0.3) * r, w, lw * 1.5)
			root.draw_arc(p + Vector2(0.4, -0.4) * r, r * 0.3, -0.8, 3.9, 10, w, lw)
		"safe":
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -0.75) * r, p + Vector2(0.75, -0.05) * r, p + Vector2(-0.75, -0.05) * r]), w)
			root.draw_rect(Rect2(p + Vector2(-0.5, -0.05) * r, Vector2(1.0, 0.65) * r), w)
		"police":
			root.draw_string(ThemeDB.fallback_font, p + Vector2(-0.45, 0.42) * r, "P", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 1.3), w)
		"hospital":
			root.draw_rect(Rect2(p + Vector2(-0.2, -0.65) * r, Vector2(0.4, 1.3) * r), w)
			root.draw_rect(Rect2(p + Vector2(-0.65, -0.2) * r, Vector2(1.3, 0.4) * r), w)
		"base":
			root.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -0.8) * r, p + Vector2(0.22, -0.2) * r, p + Vector2(0.8, -0.2) * r, p + Vector2(0.32, 0.15) * r, p + Vector2(0.5, 0.75) * r, p + Vector2(0, 0.4) * r, p + Vector2(-0.5, 0.75) * r, p + Vector2(-0.32, 0.15) * r, p + Vector2(-0.8, -0.2) * r, p + Vector2(-0.22, -0.2) * r]), w)
		"mission":
			root.draw_string(ThemeDB.fallback_font, p + Vector2(-0.5, 0.42) * r, "M", HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 1.3), Color(0.1, 0.1, 0.1))
		"m_race":   # bandeira quadriculada
			root.draw_line(p + Vector2(-0.55, -0.7) * r, p + Vector2(-0.55, 0.75) * r, w, lw)
			for yy in 3:
				for xx in 4:
					root.draw_rect(Rect2(p + Vector2(-0.5 + xx * 0.28, -0.7 + yy * 0.25) * r, Vector2(0.28, 0.25) * r), w if (xx + yy) % 2 == 0 else Color(0.08, 0.08, 0.08))
		"m_steal":  # carro + cadeado
			_car_icon(p + Vector2(-0.15, 0.05) * r, r * 0.5, w, false)
			root.draw_rect(Rect2(p + Vector2(0.25, 0.05) * r, Vector2(0.5, 0.45) * r), Color(1, 0.85, 0.2))
			root.draw_arc(p + Vector2(0.5, 0.05) * r, r * 0.17, PI, TAU, 8, Color(1, 0.85, 0.2), lw)
		"m_hit":    # mira
			root.draw_arc(p, r * 0.5, 0, TAU, 14, w, lw)
			root.draw_line(p + Vector2(0, -0.8) * r, p + Vector2(0, 0.8) * r, w, lw)
			root.draw_line(p + Vector2(-0.8, 0) * r, p + Vector2(0.8, 0) * r, w, lw)
		"m_truck":
			root.draw_rect(Rect2(p + Vector2(-0.75, -0.45) * r, Vector2(0.95, 0.75) * r), w)
			root.draw_rect(Rect2(p + Vector2(0.25, -0.2) * r, Vector2(0.5, 0.5) * r), w)
			root.draw_circle(p + Vector2(-0.45, 0.4) * r, r * 0.16, Color(0.1, 0.1, 0.1))
			root.draw_circle(p + Vector2(0.5, 0.4) * r, r * 0.16, Color(0.1, 0.1, 0.1))
		"m_moto":
			root.draw_circle(p + Vector2(-0.45, 0.3) * r, r * 0.24, w)
			root.draw_circle(p + Vector2(0.45, 0.3) * r, r * 0.24, w)
			root.draw_line(p + Vector2(-0.45, 0.25) * r, p + Vector2(0.3, -0.25) * r, w, lw)
			root.draw_rect(Rect2(p + Vector2(-0.6, -0.65) * r, Vector2(0.5, 0.45) * r), Color(1, 0.6, 0.1))
		"m_gang":
			_skull(p, r * 0.75, w, true)
