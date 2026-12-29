extends CanvasLayer
## Menus: tela inicial, pausa, configurações, lojas (armas e carros) e save/carregamento.
## Enquanto um menu está aberto o jogo fica pausado (este nó continua rodando).

const SAVE := "user://save.json"           # save antigo (vira o slot 1)
const SLOTS := 3
var slot := 1
func slot_path(n: int) -> String:
	return "user://save_slot%d.json" % n
## informações de um slot para a lista (vazio = {})
func slot_info(n: int) -> Dictionary:
	var p := slot_path(n)
	if n == 1 and not FileAccess.file_exists(p) and FileAccess.file_exists(SAVE):
		p = SAVE
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d is Dictionary else {}
func last_slot() -> int:
	var best := 0
	var bt := -1.0
	for n in range(1, SLOTS + 1):
		var d := slot_info(n)
		if not d.is_empty() and float(d.get("saved_at", 0.0)) >= bt:
			bt = float(d.get("saved_at", 0.0))
			best = n
	return best
const SETS := "user://settings.json"
const QUAL := ["BAIXO", "MÉDIO", "ALTO"]

const GUNS := [
	{"id": "pistol", "name": "Pistola", "price": 300, "ammo": 60},
	{"id": "smg", "name": "Submetralhadora", "price": 900, "ammo": 180},
	{"id": "shotgun", "name": "Espingarda", "price": 1200, "ammo": 30},
	{"id": "rifle", "name": "Fuzil", "price": 2500, "ammo": 150},
	{"id": "sniper", "name": "Sniper", "price": 4000, "ammo": 15},
	{"id": "rpg", "name": "Bazuca", "price": 8000, "ammo": 4},
	{"id": "grenade", "name": "Granadas (5)", "price": 600, "ammo": 5},
	{"id": "molotov", "name": "Coquetéis molotov (5)", "price": 450, "ammo": 5},
	{"id": "ammo_pistol", "name": "Munição de pistola (+60)", "price": 80, "pack": 60},
	{"id": "ammo_smg", "name": "Munição de submetralhadora (+150)", "price": 150, "pack": 150},
	{"id": "ammo_shotgun", "name": "Cartuchos (+20)", "price": 120, "pack": 20},
	{"id": "ammo_rifle", "name": "Munição de fuzil (+120)", "price": 300, "pack": 120},
	{"id": "ammo_sniper", "name": "Munição de sniper (+10)", "price": 400, "pack": 10},
	{"id": "ammo_rpg", "name": "Foguetes (+3)", "price": 1500, "pack": 3},
	{"id": "armor", "name": "Colete (100%)", "price": 250},
]
const CARS := [
	{"id": "bike", "name": "Bicicleta", "price": 300},
	{"id": "moto", "name": "Moto", "price": 1500},
	{"id": "sportbike", "name": "Moto esportiva", "price": 7000},
	{"id": "hatch", "name": "Hatch", "price": 3000},
	{"id": "sedan", "name": "Sedã", "price": 6000},
	{"id": "pickup", "name": "Picape", "price": 9000},
	{"id": "suv", "name": "SUV", "price": 12000},
	{"id": "van", "name": "Van", "price": 8000},
	{"id": "offroad", "name": "Fora de estrada", "price": 15000},
	{"id": "truck", "name": "Caminhão", "price": 20000},
	{"id": "sport", "name": "Esportivo", "price": 45000},
	{"id": "super", "name": "Supercarro", "price": 90000},
]
const COLORS := [Color(0.6, 0.04, 0.04), Color(0.92, 0.92, 0.93), Color(0.05, 0.05, 0.06), Color(0.06, 0.2, 0.55), Color(0.85, 0.55, 0.05), Color(0.1, 0.35, 0.15), Color(0.45, 0.47, 0.5), Color(0.4, 0.1, 0.45)]

var main: Node3D
var settings := {"blood": true, "gore": true, "quality": 1, "volume": 80, "fps": true}
var overlay: Control
var pause_btn: Button
var car_color := 3

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_load_settings()
	pause_btn = Button.new()
	pause_btn.text = "II"
	pause_btn.add_theme_font_size_override("font_size", 26)
	pause_btn.custom_minimum_size = Vector2(64, 56)
	pause_btn.pressed.connect(show_pause)
	add_child(pause_btn)

var _pshot := 0
func _process(_dt: float) -> void:
	_scroll_inertia(_dt)
	if main and main.shot != "" and OS.get_environment("PAUSE") != "" and overlay:
		_pshot += 1
		if _pshot == 25:
			get_viewport().get_texture().get_image().save_png(main.shot)
			print("PAUSESHOT")
			get_tree().quit()
	var s := get_viewport().get_visible_rect().size
	pause_btn.position = Vector2(s.x * 0.5 - 32, 38)
	pause_btn.visible = false      # Lote 39: a pausa é tocar no minimapa

# ---------------- utilidades de interface ----------------
## rolagem por arrasto (dedo ou mouse) nas listas: passou de 12 px na vertical = rolando; o botão
## onde o dedo começou é "desarmado" (movimento falso fora dele) e não dispara ao soltar
var _scrolls: Array = []
var _sc_cur: ScrollContainer = null
var _sc_y0 := 0.0
var _sc_s0 := 0.0
var _sc_drag := false
var _sc_vel := 0.0
var _sc_last := 0.0
func _input(ev: InputEvent) -> void:
	# roleta de armas: tocar fora dos botões fecha
	if wheel and ((ev is InputEventScreenTouch and ev.pressed) or (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT)):
		var inside := false
		for b in wheel.get_children():
			if b is Button and not b.disabled and b.get_global_rect().has_point(ev.position):
				inside = true
		if not inside:
			_close_wheel.call_deferred()
			get_viewport().set_input_as_handled()
			return
	# oficina: arrastar fora do painel gira a câmera em volta do carro; rodinha/pinça = zoom
	if overlay and main and not main.tune.is_empty():
		var panel_w := 660.0
		if ev is InputEventScreenDrag and ev.position.x > panel_w:
			main.tune_cam(-ev.relative.x * 0.008, ev.relative.y * 0.01)
		elif ev is InputEventMouseMotion and ev.device != InputEvent.DEVICE_ID_EMULATION and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and ev.position.x > panel_w and not _sc_drag:
			main.tune_cam(-ev.relative.x * 0.008, ev.relative.y * 0.01)
		elif ev is InputEventMouseButton and ev.pressed and ev.position.x > panel_w and ev.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			main.tune_zoom(-0.6 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 0.6)
		elif ev is InputEventMagnifyGesture:
			main.tune_zoom((1.0 - ev.factor) * 6.0)
	_scrolls = _scrolls.filter(func(x): return is_instance_valid(x) and x.is_visible_in_tree())
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_sc_cur = null
			_sc_drag = false
			_sc_vel = 0.0
			for sc in _scrolls:
				if sc.get_global_rect().has_point(ev.position):
					_sc_cur = sc
					_sc_y0 = ev.position.y
					_sc_s0 = sc.scroll_vertical
					_sc_last = ev.position.y
		else:
			_sc_cur = null if not _sc_drag else _sc_cur
			_sc_drag = false
	elif ev is InputEventMouseMotion and _sc_cur != null and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT):
		if ev.position.x < -5000.0:
			return                      # o nosso evento falso
		var dy: float = ev.position.y - _sc_y0
		if not _sc_drag and absf(dy) > 12.0:
			_sc_drag = true
			var fake := InputEventMouseMotion.new()
			fake.position = Vector2(-9999, -9999)
			fake.global_position = fake.position
			fake.button_mask = MOUSE_BUTTON_MASK_LEFT
			Input.parse_input_event(fake)
		if _sc_drag and is_instance_valid(_sc_cur):
			_sc_cur.scroll_vertical = int(_sc_s0 - dy)
			_sc_vel = (_sc_last - ev.position.y) / maxf(get_process_delta_time(), 0.008)
			_sc_last = ev.position.y
			get_viewport().set_input_as_handled()

func _scroll_inertia(dt: float) -> void:
	if _sc_drag or _sc_cur == null or not is_instance_valid(_sc_cur) or absf(_sc_vel) < 20.0:
		return
	_sc_cur.scroll_vertical += int(_sc_vel * dt)
	_sc_vel *= pow(0.04, dt)

func _open(title: String, side := false) -> VBoxContainer:
	_close()
	get_tree().paused = true
	overlay = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.15 if side else 0.62)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var center: Container
	if side:
		# painel à esquerda (o personagem aparece à direita, para provar roupas)
		center = MarginContainer.new()
		for k in ["margin_left", "margin_top", "margin_bottom"]:
			center.add_theme_constant_override(k, 14)
	else:
		center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.1, 0.94)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	sb.border_color = Color(1, 0.8, 0.2, 0.7)
	sb.set_border_width_all(2)
	pc.add_theme_stylebox_override("panel", sb)
	center.add_child(pc)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(480 if side else 560, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER    # rola arrastando o dedo
	pc.add_child(scroll)
	_scrolls.append(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 34)
	t.add_theme_color_override("font_color", Color(1, 0.82, 0.2))
	box.add_child(t)
	# altura máxima: 85% da tela (com rolagem)
	var h := get_viewport().get_visible_rect().size.y * (0.9 if side else 0.85)
	scroll.custom_minimum_size.y = minf(h, 640.0)
	return box

func _tip_cycle(tip: Label, TT) -> void:
	while is_instance_valid(tip):
		await get_tree().create_timer(TT.TIP_SECS, true, false, true).timeout
		if is_instance_valid(tip):
			tip.text = TT.pick_tip()

func _close() -> void:
	if wheel:
		_close_wheel()
	if overlay:
		overlay.queue_free()
		overlay = null
	if _menu_hud:
		_menu_hud = false
		_bg_kind = "pause"
		if main and main.hud:
			main.hud.visible = true
	get_tree().paused = false

func _btn(box: Container, text: String, cb: Callable, enabled := true) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.custom_minimum_size = Vector2(500, 60)
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(cb)
	box.add_child(b)
	return b

func _info(box: Container, text: String, color := Color(0.8, 0.8, 0.8)) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", color)
	box.add_child(l)
	return l

# ---------------- roleta de armas (câmera lenta enquanto aberta) ----------------
var wheel: Control

func show_wheel() -> void:
	if wheel or overlay:
		return
	var W := preload("res://scripts/weapons.gd")
	Engine.time_scale = 0.15
	main.hud.input_block = true
	main.hud.fire = false
	wheel = Control.new()
	wheel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(wheel)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.35)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: _close_wheel())
	wheel.add_child(bg)
	var s := get_viewport().get_visible_rect().size
	var c := s * 0.5
	var list: Array = W.ORDER.filter(func(x): return x != "molotov")      # molotov fica dentro da granada
	var R := minf(s.y * 0.42, 290.0)
	for i in list.size():
		var w: String = list[i]
		var a := -PI * 0.5 + TAU * i / list.size()
		var b := Button.new()
		var has: bool = main.combat.owned.get(w, false)
		var am: int = main.combat.ammo.get(w, 0)
		if w == "grenade":
			has = has or main.combat.owned.get("molotov", false)
			am = main.combat.ammo.get(main.combat.class_key("grenade"), 0)
		elif w == "pistol" and main.combat.vid("pistol") == "banana":
			am = main.combat.banana
		elif w == "pistol" and am <= 0 and main.combat.banana > 0:
			am = main.combat.banana       # só a banana tem munição: a classe continua escolhível
		b.text = (main.combat.wd(w).name if W.DATA.has(w) else w) + ("" if w == "fist" else "\n%d" % am)
		if main.combat.owned_variants(w).size() > 1:
			b.text += "  ◀ ▶"
		b.disabled = not has or (w != "fist" and am <= 0)
		b.custom_minimum_size = Vector2(150, 90)
		b.size = Vector2(150, 90)
		b.position = c + Vector2(cos(a), sin(a)) * R - b.size * 0.5
		b.add_theme_font_size_override("font_size", 20)
		var st := StyleBoxFlat.new()
		var cur_w: bool = w == main.combat.weapon or (w == "grenade" and main.combat.weapon == "molotov")
		st.bg_color = Color(0.1, 0.1, 0.12, 0.85) if not cur_w else Color(0.75, 0.55, 0.1, 0.9)
		st.set_corner_radius_all(45)
		st.border_color = Color(1, 0.85, 0.3, 0.8)
		st.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", st)
		# deslizar o dedo para o lado em cima da arma troca o modelo (9mm → .40 → revólver...)
		b.gui_input.connect(func(e):
			if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
				if e.pressed:
					b.set_meta("x0", e.position.x)
				elif b.has_meta("x0"):
					var dx: float = e.position.x - float(b.get_meta("x0"))
					b.remove_meta("x0")
					if absf(dx) > 36.0 and main.combat.owned_variants(w).size() > 1:
						main.combat.cycle_variant(w, 1 if dx > 0.0 else -1)
						b.set_meta("swiped", true)
						b.text = main.combat.wd(w).name + "\n%d" % main.combat.ammo.get(main.combat.class_key(w), 0) + "  ◀ ▶")
		b.pressed.connect(func():
			if b.has_meta("swiped"):
				b.remove_meta("swiped")
				return
			main.combat.select(main.combat.class_key(w)); _close_wheel())
		wheel.add_child(b)
	var lb := Label.new()
	lb.text = "ARMAS"
	lb.add_theme_font_size_override("font_size", 30)
	lb.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	lb.position = c - Vector2(45, 20)
	wheel.add_child(lb)

func _close_wheel() -> void:
	if wheel:
		wheel.queue_free()
		wheel = null
	Engine.time_scale = 1.0
	main.hud.input_block = false

# ---------------- tela de carregamento cinematográfica (entrar/sair das lojas) ----------------
var _cine: ColorRect
func cinematic(title: String, sub: String, mid: Callable) -> void:
	if _cine:
		return
	_cine = ColorRect.new()
	_cine.color = Color(0, 0, 0, 1)
	_cine.modulate.a = 0.0
	_cine.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cine.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_cine)
	var s := get_viewport().get_visible_rect().size
	for k in 2:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0)
		bar.size = Vector2(s.x, s.y * 0.12)
		bar.position = Vector2(0, 0 if k == 0 else s.y * 0.88)
		_cine.add_child(bar)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 52)
	t.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	t.add_theme_constant_override("outline_size", 8)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.size = Vector2(s.x, 70)
	t.position = Vector2(0, s.y * 0.42)
	t.modulate.a = 0.0
	_cine.add_child(t)
	var st := Label.new()
	st.text = sub
	st.add_theme_font_size_override("font_size", 22)
	st.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.size = Vector2(s.x, 40)
	st.position = Vector2(0, s.y * 0.42 + 70)
	st.modulate.a = 0.0
	_cine.add_child(st)
	main.hud.input_block = true
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_cine, "modulate:a", 1.0, 0.45)
	tw.parallel().tween_property(t, "modulate:a", 1.0, 0.45)
	tw.parallel().tween_property(st, "modulate:a", 1.0, 0.45)
	tw.tween_callback(mid)
	tw.tween_interval(0.7)
	tw.tween_property(t, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(st, "modulate:a", 0.0, 0.3)
	tw.tween_property(_cine, "modulate:a", 0.0, 0.5)
	tw.tween_callback(func(): _cine.queue_free(); _cine = null; main.hud.input_block = false)

## botão de renascer (tela de morte)
var _resp: Control
func show_respawn(text: String, cb: Callable) -> void:
	hide_respawn()
	var s := get_viewport().get_visible_rect().size
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 30)
	b.custom_minimum_size = Vector2(420, 80)
	b.position = Vector2(s.x * 0.5 - 210, s.y * 0.66)
	b.pressed.connect(cb)
	b.modulate.a = 0.0
	add_child(b)
	_resp = b
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(b, "modulate:a", 1.0, 0.5)

func hide_respawn() -> void:
	if _resp and is_instance_valid(_resp):
		_resp.queue_free()
	_resp = null

## tela de carregamento (morte, prisão): esconde o mundo sendo refeito
var _load: Control
func loading(on: bool, text := "Carregando...") -> void:
	if _load and is_instance_valid(_load):
		_load.queue_free()
		_load = null
	if not on:
		return
	var s := get_viewport().get_visible_rect().size
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.04)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	var t := Label.new()
	t.text = text
	t.add_theme_font_size_override("font_size", 34)
	t.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.size = Vector2(s.x, 60)
	t.position = Vector2(0, s.y * 0.44)
	bg.add_child(t)
	var tip := Label.new()
	var TT = preload("res://scripts/title.gd")
	tip.text = TT.pick_tip()
	# uma dica diferente a cada 15 s enquanto a tela estiver aberta (tempo real: ignora a câmera lenta da morte)
	# (Timer.ignore_time_scale não existe no 4.3: SceneTreeTimer com ignore_time_scale)
	_tip_cycle(tip, TT)
	tip.add_theme_font_size_override("font_size", 20)
	tip.add_theme_color_override("font_color", Color(0.7, 0.7, 0.72))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.size = Vector2(s.x, 40)
	tip.position = Vector2(0, s.y * 0.44 + 70)
	bg.add_child(tip)
	_load = bg

## faixas pretas de cinema (sem escurecer a tela) com um título
var _lb: Control
func letterbox(on: bool, title := "") -> void:
	if _lb:
		_lb.queue_free()
		_lb = null
	if not on:
		return
	_lb = Control.new()
	_lb.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_lb)
	var s := get_viewport().get_visible_rect().size
	for k in 2:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0)
		bar.size = Vector2(s.x, s.y * 0.13)
		bar.position = Vector2(0, 0 if k == 0 else s.y * 0.87)
		_lb.add_child(bar)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 40)
	t.add_theme_color_override("font_color", Color(0.9, 0.85, 0.8))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.size = Vector2(s.x, 60)
	t.position = Vector2(0, s.y * 0.9)
	_lb.add_child(t)

# ---------------- telas ----------------
## tela de missão: nome, descrição e opções [[texto, habilitado, Callable], ...]
func show_mission_offer(title: String, desc: String, opts: Array) -> void:
	var box := _open(title)
	var l := _info(box, desc)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(500, 0)
	for o in opts:
		var cb: Callable = o[2]
		_btn(box, o[0], func(): _close(); cb.call(), o[1])
	_btn(box, "AGORA NÃO", _close)

## escolha do trajeto do racha (trajetos prontos de graça; criar o seu custa mais)
func show_race_routes(names: Array, custom_price: int, pick: Callable, custom: Callable) -> void:
	var box := _open("ESCOLHA O TRAJETO")
	for i in names.size():
		var ii := i
		_btn(box, names[i], func(): _close(); pick.call(ii))
	_btn(box, "CRIAR MEU TRAJETO · $%d" % custom_price, func(): show_route_editor(custom_price, custom), main.money >= custom_price)
	_btn(box, "VOLTAR", _close)

## editor de trajeto: toque nos cruzamentos (grade da cidade) em ordem; trechos que não estão na mesma
## rua ganham uma curva automática; o trajeto fecha voltando ao 1º ponto
var _rt_pts: Array = []
func show_route_editor(price: int, done: Callable) -> void:
	_rt_pts = []
	var box := _open("CRIAR TRAJETO")
	_info(box, "Toque nos cruzamentos em ordem (mín. 3). A volta fecha no 1º ponto.", Color(0.9, 0.9, 0.6))
	var cv := Control.new()
	cv.custom_minimum_size = Vector2(420, 420)
	cv.mouse_filter = Control.MOUSE_FILTER_STOP
	box.add_child(cv)
	var lb := _info(box, "0 pontos")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var go_b: Button
	var refresh := func():
		lb.text = "%d pontos · %.1f km por volta" % [_rt_pts.size(), _route_len(_rt_pts) / 1000.0]
		if go_b:
			go_b.disabled = _rt_pts.size() < 3 or main.money < price
		cv.queue_redraw()
	cv.draw.connect(func():
		cv.draw_rect(Rect2(Vector2.ZERO, cv.size), Color(0.12, 0.14, 0.13))
		for q in 8:
			var a := _rt_xy(cv, Vector2i(q, 0))
			var b := _rt_xy(cv, Vector2i(q, 7))
			cv.draw_line(a, b, Color(0.35, 0.35, 0.37), 7.0)
			var c2 := _rt_xy(cv, Vector2i(0, q))
			var d2 := _rt_xy(cv, Vector2i(7, q))
			cv.draw_line(c2, d2, Color(0.35, 0.35, 0.37), 7.0)
		var full := _route_full(_rt_pts)
		for i in full.size():
			if i + 1 < full.size() or full.size() >= 3:
				var col := Color(1.0, 0.75, 0.1) if i + 1 < full.size() else Color(1.0, 0.75, 0.1, 0.4)
				cv.draw_line(_rt_xy(cv, full[i]), _rt_xy(cv, full[(i + 1) % full.size()]), col, 5.0)
		for x in range(1, 7):
			for y in range(1, 7):
				cv.draw_circle(_rt_xy(cv, Vector2i(x, y)), 9.0, Color(0.7, 0.7, 0.7))
		for i in _rt_pts.size():
			cv.draw_circle(_rt_xy(cv, _rt_pts[i]), 13.0, Color(0.2, 0.9, 0.3) if i == 0 else Color(1, 0.75, 0.1))
			cv.draw_string(ThemeDB.fallback_font, _rt_xy(cv, _rt_pts[i]) + Vector2(-6, 7), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0, 0, 0)))
	cv.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			var best := Vector2i(-1, -1)
			var bd := 30.0
			for x in range(1, 7):
				for y in range(1, 7):
					var d: float = (_rt_xy(cv, Vector2i(x, y)) - ev.position).length()
					if d < bd:
						bd = d
						best = Vector2i(x, y)
			if best.x >= 0 and (_rt_pts.is_empty() or _rt_pts[-1] != best):
				_rt_pts.append(best)
				refresh.call())
	var un := Button.new()
	un.text = "DESFAZER"
	un.custom_minimum_size = Vector2(160, 56)
	un.add_theme_font_size_override("font_size", 20)
	un.pressed.connect(func():
		if not _rt_pts.is_empty():
			_rt_pts.pop_back()
		refresh.call())
	row.add_child(un)
	var cl := Button.new()
	cl.text = "LIMPAR"
	cl.custom_minimum_size = Vector2(160, 56)
	cl.add_theme_font_size_override("font_size", 20)
	cl.pressed.connect(func():
		_rt_pts.clear()
		refresh.call())
	row.add_child(cl)
	go_b = _btn(box, "CORRER NESTE TRAJETO · $%d" % price, func():
		var r := []
		for q in _route_full(_rt_pts):
			r.append([q.x, q.y])
		_close()
		done.call(r), false)
	_btn(box, "VOLTAR", _close)
	refresh.call()

func _rt_xy(cv: Control, q: Vector2i) -> Vector2:
	var m := 22.0
	var st: float = (minf(cv.size.x, cv.size.y) - m * 2.0) / 7.0
	return Vector2(m + q.x * st, m + (7 - q.y) * st)      # norte (+z) para cima

## pontos tocados + curvas automáticas (trechos sempre por uma rua só) + volta ao 1º
func _route_full(pts: Array) -> Array:
	var out: Array = []
	for i in pts.size():
		var q: Vector2i = pts[i]
		if not out.is_empty():
			var pr: Vector2i = out[-1]
			if pr.x != q.x and pr.y != q.y:
				out.append(Vector2i(q.x, pr.y))
		if out.is_empty() or out[-1] != q:
			out.append(q)
	if out.size() >= 3:
		var last: Vector2i = out[-1]
		var first: Vector2i = out[0]
		if last.x != first.x and last.y != first.y:
			out.append(Vector2i(first.x, last.y))
	return out

func _route_len(pts: Array) -> float:
	var full := _route_full(pts)
	var L := 0.0
	for i in full.size():
		var a: Vector2i = full[i]
		var b: Vector2i = full[(i + 1) % full.size()]
		L += (absf(a.x - b.x) + absf(a.y - b.y)) * 64.0
	return L if full.size() >= 3 else 0.0

## placar do racha: posição, nome e tempo de cada um; CONTINUAR reinicia o mundo no estacionamento
func show_race_results(rows: Array, prize: int, done: Callable) -> void:
	var box := _open("RESULTADO DO RACHA")
	for i in rows.size():
		var r: Dictionary = rows[i]
		var t: float = r.t
		var ts := "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]
		var l := _info(box, "%dº   %s   %s%s" % [i + 1, r.name, "~" if r.est else "", ts], Color(1, 0.85, 0.2) if r.me else Color(0.92, 0.92, 0.92))
		l.add_theme_font_size_override("font_size", 34)
	_info(box, "Prêmio: $%d" % prize if prize > 0 else "Sem prêmio desta vez", Color(0.5, 1.0, 0.5) if prize > 0 else Color(0.7, 0.7, 0.7))
	_btn(box, "CONTINUAR", func(): _close(); done.call())

## menu do racha: voltar ao último ponto, recomeçar ou desistir
func show_race_menu() -> void:
	var box := _open("RACHA")
	_btn(box, "VOLTAR AO ÚLTIMO PONTO", func(): _close(); main.missions.race_to_checkpoint())
	_btn(box, "RECOMEÇAR DO INÍCIO", func(): _close(); main.missions.race_restart())
	_btn(box, "DESISTIR", func(): _close(); main.missions.fail("Você desistiu"))
	_btn(box, "CONTINUAR", _close)

var _slot_back := Callable()
var _menu_bg: Texture2D        # fundo do menu inicial: o jogo sem HUD, desfocado
var _menu_hud := false         # o menu inicial escondeu o HUD (volta ao fechar)
var _bg_kind := "pause"        # qual fundo as telas no estilo da pausa usam
func show_main_menu() -> void:
	_slot_back = show_main_menu
	_bg_kind = "menu"
	if _menu_bg == null:
		# esconde o HUD, espera 1 quadro e fotografa o jogo (o fundo fica desfocado)
		_close()
		get_tree().paused = true
		main.hud.visible = false
		_menu_hud = true
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img and not img.is_empty():
			img.resize(maxi(16, img.get_width() / 8), maxi(9, img.get_height() / 8), Image.INTERPOLATE_BILINEAR)
			_menu_bg = ImageTexture.create_from_image(img)
	var root := _pstage()
	main.hud.visible = false
	_menu_hud = true
	var s := get_viewport().get_visible_rect().size
	var x0 := 40.0
	var y := maxf(36.0, s.y * 0.5 - 250.0)
	var ls := last_slot()
	var cont := _pbtn(root, Rect2(x0, y, 560, 104), "CONTINUAR" + ("  ·  slot %d" % ls if ls > 0 else ""), "play", Color(0.2, 0.55, 1.0), 46, func(): slot = ls; main.load_game(); _close())
	cont.disabled = ls <= 0
	y += 122.0
	_pbtn(root, Rect2(x0 + 10, y, 470, 74), "NOVO JOGO", "plus", Color(1, 1, 1, 0.35), 32, func(): show_slots("new"))
	y += 86.0
	_pbtn(root, Rect2(x0 + 10, y, 470, 74), "CONFIGURAÇÕES", "gear", Color(1, 1, 1, 0.35), 32, func(): show_settings(show_main_menu))
	y += 86.0
	var ld := _pbtn(root, Rect2(x0 + 10, y, 470, 50), "CARREGAR OUTRO SLOT", "save", Color(1, 1, 1, 0.25), 22, func(): show_slots("load"))
	ld.disabled = ls <= 0
	y += 64.0
	_pbtn(root, Rect2(x0 + 10, y, 300, 68), "SAIR", "exit", Color(0.95, 0.2, 0.2), 30, func(): get_tree().quit())
	# nome do jogo à direita
	var t := Label.new()
	t.text = "CRAZY\nTHIEF\nDUDE"
	t.add_theme_font_override("font", _pf())
	t.add_theme_font_size_override("font_size", 92)
	t.add_theme_color_override("font_color", Color(1, 0.82, 0.2))
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	t.add_theme_constant_override("outline_size", 14)
	t.add_theme_constant_override("line_spacing", -18)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	t.position = Vector2(s.x - 640, s.y * 0.5 - 200)
	t.size = Vector2(600, 400)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(t)

## fundo das telas no estilo da pausa: imagem do jogo desfocada (ou escuro se não houver)
func _pstage() -> Control:
	var keep := _menu_hud
	var kind := _bg_kind
	_close()
	_bg_kind = kind
	if keep:
		main.hud.visible = false
		_menu_hud = true
	get_tree().paused = true
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	overlay = root
	var tex: Texture2D = _menu_bg if _bg_kind == "menu" else _pause_bg
	var bg: Control
	if tex:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tr.material = _blur()
		bg = tr
	else:
		var cr := ColorRect.new()
		cr.color = Color(0.04, 0.05, 0.08, 0.92)
		bg = cr
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	return root

func _blur() -> ShaderMaterial:
	if _blur_mat == null:
		_blur_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = BLUR_SHADER
		_blur_mat.shader = sh
	return _blur_mat

func _pf() -> FontVariation:
	if _pfont == null:
		_pfont = FontVariation.new()
		_pfont.base_font = ThemeDB.fallback_font
		_pfont.variation_embolden = 1.0
		_pfont.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.2, 1), Vector2.ZERO)
	return _pfont

var _plist_w := 760.0
## tela de lista no estilo da pausa (configurações, códigos, coleções, slots): título
## inclinado em cima, lista de botões inclinados com rolagem pelo dedo
var _plast := ""
func _popen(title: String, icon := "gear") -> VBoxContainer:
	# a mesma tela redesenhada (ex.: trocar uma opção) mantém a rolagem
	var keep_sc := -1
	if _plast == title and overlay and _scrolls.size() > 0 and is_instance_valid(_scrolls[-1]):
		keep_sc = _scrolls[-1].scroll_vertical
	_plast = title
	var root := _pstage()
	var s := get_viewport().get_visible_rect().size
	_plist_w = minf(s.x - 80.0, 900.0)
	var hd := Control.new()
	hd.position = Vector2(40, 22)
	hd.size = Vector2(_plist_w, 70)
	hd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hd)
	hd.draw.connect(func():
		hd.draw_colored_polygon(PackedVector2Array([Vector2(14, 0), Vector2(26, 0), Vector2(12, 70), Vector2(0, 70)]), Color(1, 0.82, 0.2))
		_picon(hd, icon, Vector2(70, 35), 22.0))
	var t := Label.new()
	t.text = title
	t.add_theme_font_override("font", _pf())
	t.add_theme_font_size_override("font_size", 44)
	t.add_theme_color_override("font_color", Color(0.97, 0.97, 0.99))
	t.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	t.add_theme_constant_override("outline_size", 8)
	t.position = Vector2(110, 0)
	t.size = Vector2(_plist_w - 110, 70)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hd.add_child(t)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(40, 108)
	scroll.size = Vector2(_plist_w + 30, s.y - 124)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	root.add_child(scroll)
	_scrolls.append(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size.x = _plist_w
	scroll.add_child(box)
	if keep_sc > 0:
		_keep_scroll(scroll, keep_sc)
	return box

func _keep_scroll(sc: ScrollContainer, v: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(sc):
		sc.scroll_vertical = v

## botão inclinado dentro da lista de `_popen`
func _pb(box: Container, text: String, cb: Callable, enabled := true, icon := "", accent := Color(1, 1, 1, 0.35), h := 60.0, fs := 25) -> Button:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(_plist_w, h)
	box.add_child(holder)
	var b := _pbtn(holder, Rect2(14, 0, _plist_w - 28, h), text, icon, accent, fs, cb)
	b.disabled = not enabled
	if not enabled:
		b.modulate = Color(1, 1, 1, 0.45)
	return b

## texto à esquerda na lista de `_popen`
func _pinfo(box: Container, text: String, color := Color(0.85, 0.85, 0.88), fs := 20) -> Label:
	var l := _info(box, text, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = _plist_w - 30
	return l

## slots de save: carregar, novo jogo (escolhe onde salvar) ou salvar
func show_slots(mode: String) -> void:
	var box := _popen({"load": "CARREGAR JOGO", "new": "NOVO JOGO · escolha o slot", "save": "SALVAR JOGO"}[mode], "plus" if mode == "new" else "save")
	for n in range(1, SLOTS + 1):
		var d := slot_info(n)
		var txt := "SLOT %d · vazio" % n
		if not d.is_empty():
			var dt := Time.get_datetime_dict_from_unix_time(int(d.get("saved_at", 0.0)))
			var pm := int(d.get("play_s", 0.0)) / 60
			txt = "SLOT %d · $%d · %dh%02d de jogo · salvo %02d/%02d %02d:%02d" % [n, int(d.get("money", 0)), pm / 60, pm % 60, dt.day, dt.month, dt.hour, dt.minute]
		var nn := n
		match mode:
			"load":
				_pb(box, txt, func(): slot = nn; main.load_game(); _close(), not d.is_empty(), "play", Color(0.2, 0.55, 1.0), 66, 22)
			"new":
				_pb(box, txt + ("  (será apagado)" if not d.is_empty() else ""), func(): slot = nn; main.new_game(); _close(), true, "plus", Color(0.3, 0.9, 0.4), 66, 22)
			"save":
				_pb(box, txt, func(): slot = nn; save_game(); show_slots("save"), true, "save", Color(1, 1, 1, 0.35), 66, 22)
	if mode == "save":
		_pinfo(box, "Jogando no slot %d" % slot, Color(0.4, 1, 0.4))
	_pb(box, "VOLTAR", (func(): show_pause(true)) if mode == "save" else (_slot_back if _slot_back.is_valid() else show_main_menu), true, "exit", Color(0.95, 0.2, 0.2))

## ---------------------------------------------------------------- pausa (Lote 39)
## Abre ao tocar no minimapa. Fundo = imagem do próprio jogo desfocada (as últimas capturas
## ficam guardadas e cada pausa sorteia uma), botões inclinados à esquerda e o mapa à direita.
var _snaps: Array = []          # ImageTexture das últimas pausas (pequenas, já reduzidas)
var _pause_bg: Texture2D
const BLUR_SHADER := """
shader_type canvas_item;
uniform float rad = 1.6;
void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE * rad;
	vec4 c = vec4(0.0);
	float w = 0.0;
	for (int x = -3; x <= 3; x++) {
		for (int y = -3; y <= 3; y++) {
			float k = exp(-float(x * x + y * y) / 6.0);
			c += texture(TEXTURE, UV + vec2(float(x), float(y)) * px) * k;
			w += k;
		}
	}
	c /= w;
	float v = 1.0 - 0.55 * length(UV - vec2(0.5)) ;
	COLOR = vec4(c.rgb * 0.62 * v, 1.0);
}
"""
var _blur_mat: ShaderMaterial

func _capture_bg() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	img.resize(maxi(16, img.get_width() / 8), maxi(9, img.get_height() / 8), Image.INTERPOLATE_BILINEAR)
	_snaps.append(ImageTexture.create_from_image(img))
	if _snaps.size() > 8:
		_snaps.pop_front()

func show_pause(keep_bg := false) -> void:
	_bg_kind = "pause"
	if not keep_bg and (overlay == null or _pause_bg == null):
		_capture_bg()
		if not _snaps.is_empty():
			_pause_bg = _snaps[randi() % _snaps.size()]
	_close()
	get_tree().paused = true
	var s := get_viewport().get_visible_rect().size
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	overlay = root
	var bg: Control
	if _pause_bg:
		var tr := TextureRect.new()
		tr.texture = _pause_bg
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		if _blur_mat == null:
			_blur_mat = ShaderMaterial.new()
			var sh := Shader.new()
			sh.code = BLUR_SHADER
			_blur_mat.shader = sh
		tr.material = _blur_mat
		bg = tr
	else:
		var cr := ColorRect.new()
		cr.color = Color(0.04, 0.05, 0.08, 0.9)
		bg = cr
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	# coluna da esquerda
	var x0 := 40.0
	var y := maxf(36.0, s.y * 0.5 - 300.0)
	_pbtn(root, Rect2(x0, y, 560, 104), "CONTINUAR", "play", Color(0.2, 0.55, 1.0), 52, _close)
	y += 122.0
	var bw := 470.0
	var bh := 70.0
	var items := [
		["SALVAR JOGO", "save", func(): save_game(); main._msg("Jogo salvo no slot %d" % slot, true)],
		["NOVO JOGO", "plus", func(): _slot_back = func(): show_pause(true); show_slots("new")],
		["CONFIGURAÇÕES", "gear", func(): show_settings(func(): show_pause(true))],
		["CÓDIGOS", "code", show_cheats],
		["COLEÇÕES", "star", show_collections],
	]
	for it in items:
		_pbtn(root, Rect2(x0 + 10, y, bw, bh), it[0], it[1], Color(1, 1, 1, 0.35), 32, it[2])
		y += bh + 12.0
	_pbtn(root, Rect2(x0 + 10, y, bw, 48), "SALVAR EM OUTRO SLOT", "save", Color(1, 1, 1, 0.25), 22, func(): show_slots("save"))
	y += 62.0
	_pbtn(root, Rect2(x0 + 10, y, 228, 64), "SAIR", "exit", Color(0.95, 0.2, 0.2), 28, func(): save_game(); get_tree().quit())
	_pbtn(root, Rect2(x0 + 252, y, 228, 64), "MENU", "menu", Color(0.6, 0.3, 1.0), 28, func(): save_game(); _to_title())
	# mapa à direita
	var mw := minf(s.x - 700.0, 560.0)
	var mx := s.x - mw - 40.0
	if mw > 240.0:
		_pbtn(root, Rect2(mx + mw - 430, 30, 430, 62), "VISUALIZAR MAPA", "pin", Color(0.2, 0.55, 1.0), 28, func():
			_close()
			main.hud.map_back = func(): show_pause(true)
			main.hud.open_map())
		var mr := Rect2(mx, 110, mw, s.y - 150)
		var pc := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.18, 0.3, 0.92)
		sb.set_corner_radius_all(16)
		sb.border_color = Color(1, 1, 1, 0.85)
		sb.set_border_width_all(3)
		pc.add_theme_stylebox_override("panel", sb)
		pc.position = mr.position
		pc.size = mr.size
		pc.clip_contents = true
		pc.mouse_filter = Control.MOUSE_FILTER_STOP
		root.add_child(pc)
		pc.draw.connect(func(): main.hud.draw_map_preview(pc, Rect2(Vector2(10, 10), mr.size - Vector2(20, 20))))
		pc.gui_input.connect(func(ev):
			if (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
				_close()
				main.hud.map_back = func(): show_pause(true)
				main.hud.open_map())

var _pfont: FontVariation
## botão inclinado da pausa: fundo escuro, faixa colorida à esquerda, ícone e texto em itálico
func _pbtn(parent: Control, r: Rect2, text: String, icon: String, accent: Color, fs: int, cb: Callable) -> Button:
	var b := Button.new()
	b.position = r.position
	b.size = r.size
	b.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.035, 0.05, 0.86) if st != "pressed" else Color(0.12, 0.14, 0.2, 0.95)
		sb.skew = Vector2(0.22, 0)
		sb.set_corner_radius_all(6)
		sb.border_color = Color(1, 1, 1, 0.22) if st != "hover" else Color(1, 1, 1, 0.5)
		sb.set_border_width_all(2)
		sb.border_width_left = 9
		sb.border_color = accent if st != "focus" else accent
		if st == "normal":
			sb.border_color = accent
		sb.shadow_color = Color(0, 0, 0, 0.5)
		sb.shadow_size = 8
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(cb)
	parent.add_child(b)
	var lb := Label.new()
	lb.text = text
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_font_override("font", _pf())
	lb.add_theme_color_override("font_color", Color(0.95, 0.95, 0.97))
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 6)
	lb.position = Vector2(r.size.y * 1.15 + 6, 0)
	lb.size = Vector2(r.size.x - r.size.y * 1.15 - 10, r.size.y)
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(lb)
	var ic := Control.new()
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.position = Vector2(r.size.y * 0.15 + 8, 0)
	ic.size = Vector2(r.size.y, r.size.y)
	b.add_child(ic)
	ic.draw.connect(func(): _picon(ic, icon, ic.size * 0.5, ic.size.y * 0.3))
	return b

## ícones da pausa (vetoriais, brancos)
func _picon(cv: Control, k: String, c: Vector2, r: float) -> void:
	var w := Color(0.96, 0.96, 0.98)
	var lw := maxf(2.5, r * 0.16)
	match k:
		"play":
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.6, -0.85) * r, c + Vector2(0.9, 0) * r, c + Vector2(-0.6, 0.85) * r]), w)
		"save":
			cv.draw_rect(Rect2(c - Vector2(0.8, 0.8) * r, Vector2(1.6, 1.6) * r), w, false, lw)
			cv.draw_rect(Rect2(c + Vector2(-0.45, -0.8) * r, Vector2(0.9, 0.55) * r), w)
			cv.draw_rect(Rect2(c + Vector2(-0.5, 0.2) * r, Vector2(1.0, 0.6) * r), w, false, lw * 0.8)
		"plus":
			cv.draw_arc(c, r * 0.9, 0, TAU, 32, w, lw)
			cv.draw_line(c + Vector2(-0.5, 0) * r, c + Vector2(0.5, 0) * r, w, lw)
			cv.draw_line(c + Vector2(0, -0.5) * r, c + Vector2(0, 0.5) * r, w, lw)
		"gear":
			for i in 8:
				var a := i * TAU / 8.0
				cv.draw_line(c + Vector2(cos(a), sin(a)) * r * 0.55, c + Vector2(cos(a), sin(a)) * r * 0.98, w, lw * 1.6)
			cv.draw_circle(c, r * 0.65, w)
			cv.draw_circle(c, r * 0.28, Color(0.03, 0.035, 0.05))
		"code":
			cv.draw_polyline(PackedVector2Array([c + Vector2(-0.35, -0.6) * r, c + Vector2(-0.95, 0) * r, c + Vector2(-0.35, 0.6) * r]), w, lw)
			cv.draw_polyline(PackedVector2Array([c + Vector2(0.35, -0.6) * r, c + Vector2(0.95, 0) * r, c + Vector2(0.35, 0.6) * r]), w, lw)
			cv.draw_line(c + Vector2(0.2, -0.75) * r, c + Vector2(-0.2, 0.75) * r, w, lw)
		"star":
			var pts := PackedVector2Array()
			for i in 10:
				var a := -PI / 2.0 + i * PI / 5.0
				pts.append(c + Vector2(cos(a), sin(a)) * r * (0.95 if i % 2 == 0 else 0.42))
			cv.draw_colored_polygon(pts, w)
		"exit":
			cv.draw_rect(Rect2(c + Vector2(-0.8, -0.85) * r, Vector2(0.9, 1.7) * r), w, false, lw)
			cv.draw_line(c + Vector2(-0.2, 0) * r, c + Vector2(0.85, 0) * r, w, lw)
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(1.0, 0) * r, c + Vector2(0.6, -0.35) * r, c + Vector2(0.6, 0.35) * r]), w)
		"menu":
			for i in 3:
				cv.draw_line(c + Vector2(-0.8, -0.6 + i * 0.6) * r, c + Vector2(0.8, -0.6 + i * 0.6) * r, w, lw * 1.2)
		"pin":
			cv.draw_circle(c + Vector2(0, -0.3) * r, r * 0.6, w)
			cv.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.52, -0.05) * r, c + Vector2(0.52, -0.05) * r, c + Vector2(0, 0.95) * r]), w)
			cv.draw_circle(c + Vector2(0, -0.3) * r, r * 0.24, Color(0.03, 0.035, 0.05))

## volta para a tela de título de verdade (recarrega a cena: o mundo é montado de novo ao INICIAR)
func _to_title() -> void:
	_close()
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().reload_current_scene.call_deferred()

## coleções: relíquias, carros raros e fotos de lugares (Lote 28b)
func show_collections() -> void:
	var box := _popen("COLEÇÕES", "star")
	if main.collect:
		for ln in main.collect.lines():
			_pinfo(box, ln[0], ln[1], 19)
	_pb(box, "VOLTAR", func(): show_pause(true), true, "exit", Color(0.95, 0.2, 0.2))

## códigos (Lote 55): o jogador digita o nome do código (as anotações do celular têm todos);
## depois de digitado uma vez ele fica salvo e vira um botão de liga/desliga (ou de aplicar de novo)
func show_cheats(msg := "", mc := Color(0.85, 0.85, 0.88)) -> void:
	var box := _popen("CÓDIGOS", "code")
	var ch = main.cheats
	_pinfo(box, "Digite o código (veja o app ANOTAÇÕES do celular):", Color(0.85, 0.85, 0.9), 19)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var le := LineEdit.new()
	le.placeholder_text = "digite aqui..."
	le.custom_minimum_size = Vector2(0, 58)
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.add_theme_font_size_override("font_size", 26)
	le.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	row.add_child(le)
	var go := func(t: String):
		# Lote 58: código escondido (não aparece nas anotações) = teste automático de desempenho
		if preload("res://scripts/cheats.gd").norm(t) == "testededesempenho" and main.autobench:
			_close()
			get_tree().paused = false
			main.autobench.start()
			return
		var c: Dictionary = ch.enter(t)
		if c.is_empty():
			main.audio.play("swoosh", null, -4.0)
			show_cheats("Código inválido", Color(1, 0.4, 0.35))
		else:
			main.audio.play("cash")
			_save_codes()
			show_cheats("CÓDIGO ATIVADO: %s" % c.name, Color(0.4, 1, 0.5))
	le.text_submitted.connect(func(t): go.call(t))
	var ok := Button.new()
	ok.text = "ATIVAR"
	ok.custom_minimum_size = Vector2(150, 58)
	ok.add_theme_font_size_override("font_size", 24)
	ok.pressed.connect(func(): go.call(le.text))
	row.add_child(ok)
	if msg != "":
		_pinfo(box, msg, mc, 22)
	for c in preload("res://scripts/cheats.gd").LIST:
		if c.id not in ch.unlocked:
			continue
		var cid: String = c.id
		if c.toggle:
			_pb(box, "%s: %s" % [c.name, _on(ch.is_on(cid))], func(): ch.set_on(cid, not ch.is_on(cid)); show_cheats())
		else:
			_pb(box, "%s (aplicar)" % c.name, func(): ch.apply(cid); show_cheats("Aplicado: %s" % c.name, Color(0.4, 1, 0.5)))
	_pinfo(box, "Dinheiro: $%d   ·   Procurado: %d★" % [main.money, main.wanted], Color(0.4, 1, 0.4), 22)
	var dr = main.director
	if dr:
		_pb(box, "MODO DIRETOR (câmera livre, sem HUD)", func():
			_close()
			if not dr.start():
				main._msg("Saia do veículo para usar o Modo Diretor", true), true, "pin", Color(0.3, 0.8, 1.0))
		_pb(box, "Opacidade do joystick (Modo Diretor): %d%%" % int(round(dr.joy_alpha * 100.0)), func(): dr.joy_alpha = fmod(snappedf(dr.joy_alpha, 0.2) + 0.2, 1.2); show_cheats())
		_pb(box, "Velocidade de voo (Modo Diretor): %s" % dr.SPEED_NAMES[dr.speed_i], func(): dr.speed_i = (dr.speed_i + 1) % dr.SPEEDS.size(); show_cheats())
		_pb(box, "MENU DE SPAWN (veículos, armas, objetos...)", func(): show_spawn(""), true, "plus", Color(1.0, 0.8, 0.2))
		_pb(box, "Ignorado pela IA: %s" % _on(main.ai_ignore), func(): main.ai_ignore = not main.ai_ignore; show_cheats())
		_pinfo(box, "Ignorado: inimigos e animais não atacam você, mas continuam brigando entre si.", Color(0.8, 0.8, 0.85), 17)
	_pb(box, "VOLTAR", func(): show_pause(true), true, "exit", Color(0.95, 0.2, 0.2))

## Lote 45: menu de spawn (categoria → item); o item aparece na frente do jogador
## (ou de onde a câmera do Modo Diretor está olhando)
func show_spawn(cat: String) -> void:
	var dr = main.director
	if cat == "":
		var box := _popen("SPAWN", "plus")
		for c in dr.catalog():
			var cid: String = c[1]
			_pb(box, c[0], func(): show_spawn(cid))
		_pb(box, "Ignorado pela IA: %s" % _on(main.ai_ignore), func(): main.ai_ignore = not main.ai_ignore; show_spawn(""))
		_pb(box, "VOLTAR", func(): show_cheats(), true, "exit", Color(0.95, 0.2, 0.2))
		return
	var title := ""
	var items: Array = []
	for c in dr.catalog():
		if c[1] == cat:
			title = c[0]
			items = c[2]
	var box2 := _popen(title, "plus")
	for it in items:
		var iid: String = it[1]
		_pb(box2, it[0], func():
			var r: String = dr.spawn(cat, iid, str(it[0]))
			_close()
			if r != "":
				main._msg(r + ": " + str(it[0]), true))
	_pb(box2, "VOLTAR", func(): show_spawn(""), true, "exit", Color(0.95, 0.2, 0.2))

func show_settings(back: Callable) -> void:
	var box := _popen("CONFIGURAÇÕES", "gear")
	_pb(box, "Sangue: %s" % _on(settings.blood), func(): settings.blood = not settings.blood; _apply(); show_settings(back))
	_pb(box, "Gore (membros arrancados): %s" % _on(settings.gore), func(): settings.gore = not settings.gore; _apply(); show_settings(back))
	_pb(box, "Qualidade gráfica: %s" % QUAL[settings.quality], func(): settings.quality = (settings.quality + 1) % 3; _apply(); show_settings(back))
	_pb(box, "Renderização (distância): %s" % ["Baixa (neblina perto)", "Média", "Alta (sem neblina)"][clampi(int(settings.get("render", 1)), 0, 2)], func(): settings.render = (clampi(int(settings.get("render", 1)), 0, 2) + 1) % 3; _apply(); show_settings(back))
	_pb(box, "População (pedestres/trânsito): %s" % ["Muito baixa (até 5)", "Baixa (~15)", "Média (~30)", "Alta (40+)"][clampi(int(settings.get("pop", 2)), 0, 3)], func(): settings.pop = (clampi(int(settings.get("pop", 2)), 0, 3) + 1) % 4; _apply(); show_settings(back))
	_pb(box, "Clima: %s" % CLIMA[clampi(int(settings.get("weather", 0)), 0, 3)], func(): settings.weather = (clampi(int(settings.get("weather", 0)), 0, 3) + 1) % 4; _apply(); show_settings(back))
	_pb(box, "Música do jogo (perseguição, praia): %s" % _on(settings.get("music", true)), func(): settings.music = not settings.get("music", true); _apply(); show_settings(back))
	_pb(box, "Volume do rádio do carro: %d%%" % int(settings.get("radio_vol", 80)), func(): settings.radio_vol = (int(settings.get("radio_vol", 80)) + 20) % 120; _apply(); show_settings(back))
	_pb(box, "Volume da voz do personagem: %d%%" % int(settings.get("voice_vol", 100)), func(): settings.voice_vol = (int(settings.get("voice_vol", 100)) + 20) % 120; _apply(); show_settings(back); if main.pvoice: main.pvoice.say("mg_hit"))
	_pb(box, "Volume: %d%%" % settings.volume, func(): settings.volume = (settings.volume + 20) % 120; _apply(); show_settings(back))
	_pb(box, "Contador de FPS: %s" % _on(settings.fps), func(): settings.fps = not settings.fps; _apply(); show_settings(back))
	_pb(box, "Limitar FPS (vsync): %s" % ("Ligado (60/30/20)" if settings.get("vsync", false) else "Desligado (FPS livre)"), func(): settings.vsync = not settings.get("vsync", false); _apply(); show_settings(back))
	var gl_now: bool = main.is_gl()
	var gl_want: bool = FileAccess.file_exists(main.RENDER_CFG)
	_pb(box, "Motor gráfico: %s%s" % ["OpenGL (mais leve em celular fraco)" if gl_want else "Vulkan (padrão)", "" if gl_now == gl_want else " · vale ao abrir de novo"], func(): _toggle_gl(back))
	_pb(box, "Câmera: %s" % CAMS[clampi(int(settings.get("cam", 1)), 0, 2)], func(): settings.cam = (clampi(int(settings.get("cam", 1)), 0, 2) + 1) % 3; _apply(); show_settings(back))
	_pb(box, "Direção do carro: %s" % ["Setas ◀ ▶", "Analógico"][clampi(int(settings.get("steer", 0)), 0, 1)], func(): settings.steer = 1 - clampi(int(settings.get("steer", 0)), 0, 1); _apply(); show_settings(back))
	_pb(box, "EDITAR HUD (posição e tamanho dos botões)", func(): open_hud_editor(back))
	_pb(box, "VOLTAR", back, true, "exit", Color(0.95, 0.2, 0.2))

func _toggle_gl(back: Callable) -> void:
	var want: bool = not FileAccess.file_exists(main.RENDER_CFG)
	main.set_gl(want)
	var box := _popen("MOTOR GRÁFICO", "gear")
	_pinfo(box, "Motor %s escolhido. O jogo precisa fechar e abrir de novo para trocar.\nSe o OpenGL não abrir, o jogo volta sozinho ao Vulkan na abertura seguinte." % ("OpenGL" if want else "Vulkan"))
	_pb(box, "SALVAR E FECHAR AGORA", func(): save_game(); get_tree().quit(), true, "exit", Color(0.95, 0.6, 0.2))
	_pb(box, "DEPOIS (VOLTAR)", func(): show_settings(back))

const CLIMA := ["Automático (muda sozinho)", "Sempre limpo", "Sempre chuva", "Tempestade"]
const CAMS := ["Perto", "Média", "Longe", "Primeira pessoa"]

# ---------------------------------------------------------------- editor de HUD
var _hed: Control
var _hed_back: Callable
var _hed_drive := false
func open_hud_editor(back: Callable) -> void:
	_close()
	_hed_back = back
	_hed_mode = 0
	_hed_drive = false
	get_tree().paused = true
	var h = main.hud
	h.edit_mode = true
	h.edit_sel = ""
	_hed_flags()
	var s := get_viewport().get_visible_rect().size
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.1, 0.92)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	sb.border_color = Color(1, 0.8, 0.2, 0.8)
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	p.add_child(row)
	var mk := func(t: String, cb: Callable) -> void:
		var b := Button.new()
		b.text = t
		b.custom_minimum_size = Vector2(0, 54)
		b.add_theme_font_size_override("font_size", 20)
		b.pressed.connect(cb)
		row.add_child(b)
	mk.call("A pé / Dirigindo / Nadando / Minijogo", func(): _hed_mode = (_hed_mode + 1) % 4; _hed_drive = _hed_mode == 1; _hed_flags())
	mk.call("  −  ", func(): h.edit_scale(0.9))
	mk.call("  +  ", func(): h.edit_scale(1.1))
	# transparência separada: botões, minimapa e textos (0% … 100%, um toque = +15%)
	for g in [["Botões", "hud_alpha"], ["Minimapa", "mm_alpha"], ["Textos", "txt_alpha"]]:
		var tb := Button.new()
		var nm: String = g[0]
		var key: String = g[1]
		tb.text = "%s %d%%" % [nm, int(round((1.0 - float(h.get(key))) * 100.0))]
		tb.custom_minimum_size = Vector2(0, 54)
		tb.add_theme_font_size_override("font_size", 18)
		tb.pressed.connect(func():
			var tr: float = 1.0 - float(h.get(key))
			tr = 0.0 if tr >= 0.99 else minf(1.0, tr + 0.15)
			if tr > 0.89:
				tr = 1.0
			h.set(key, 1.0 - tr)
			tb.text = "%s %d%%" % [nm, int(round(tr * 100.0))])
		row.add_child(tb)
	mk.call("Restaurar", func(): h.layout_ovr = {}; h.hud_alpha = 1.0; h.mm_alpha = 1.0; h.txt_alpha = 1.0; h.root.queue_redraw())
	mk.call("SALVAR", func(): _hed_close(true))
	mk.call("Cancelar", func(): _hed_close(false))
	p.position = Vector2(s.x * 0.5 - 430, 8)
	_hed = p
	_hed_saved = [h.layout_ovr.duplicate(true), h.hud_alpha, h.mm_alpha, h.txt_alpha]
	await get_tree().process_frame
	if is_instance_valid(p):
		p.position.x = s.x * 0.5 - p.size.x * 0.5
		h.edit_block = Rect2(p.position, p.size)

var _hed_saved := []
var _hed_mode := 0
## mostra todos os botões possíveis do modo escolhido (a pé ou dirigindo) para poder arrumar
func _hed_flags() -> void:
	var h = main.hud
	h.driving = _hed_drive
	h.can_enter = true
	h.armed = _hed_drive
	h.siren_avail = _hed_drive
	h.radio_avail = _hed_drive
	h.lights_avail = _hed_drive
	h.hbrake_avail = _hed_drive
	h.rob_avail = not _hed_drive
	h.hostage_on = false
	h.swim_mode = _hed_mode == 2         # nadando: MERGULHAR e SUBIR aparecem para arrumar
	h.minigame = _hed_mode == 3
	h.arrows_ok = _hed_drive
	h.passenger = false
	h.tuning = false
	h.shop_label = "LOJA"
	h.mask_avail = not _hed_drive
	h.root.queue_redraw()

func _hed_close(save: bool) -> void:
	var h = main.hud
	if save:
		settings["hud_layout2"] = h.layout_ovr.duplicate(true)
		settings["hud_alpha"] = h.hud_alpha
		settings["hud_alpha_mm"] = h.mm_alpha
		settings["hud_alpha_txt"] = h.txt_alpha
		_apply()
	else:
		h.layout_ovr = _hed_saved[0]
		h.hud_alpha = _hed_saved[1]
		h.mm_alpha = _hed_saved[2]
		h.txt_alpha = _hed_saved[3]
	h.edit_mode = false
	h.edit_sel = ""
	h.edit_block = Rect2()
	if _hed and is_instance_valid(_hed):
		_hed.queue_free()
	_hed = null
	get_tree().paused = false
	if _hed_back.is_valid():
		_hed_back.call()

func _save_codes() -> void:
	settings["codes"] = main.cheats.unlocked.duplicate()
	var f := FileAccess.open(SETS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))

func _on(v: bool) -> String:
	return "LIGADO" if v else "DESLIGADO"

## quiosque MERGULHO & PRAIA: roupa de praia, roupa de mergulho (fôlego ~4×), arpão e flechas
func show_beach_shop() -> void:
	var box := _open("MERGULHO & PRAIA")
	var p = main.player
	var c = main.combat
	var st: String = str(p.outfit.get("style", ""))
	_info(box, "Dinheiro: $%d" % main.money, Color(0.4, 1, 0.4))
	var wear := func(style: String, price: int) -> void:
		if p.outfit.get("bought_" + style, false):
			price = 0
		if main.money < price:
			main._msg("Dinheiro insuficiente", true)
			return
		main.money -= price
		p.outfit["bought_" + style] = true
		p.outfit.style = style
		p.rebuild_body()
		c._equip()
		main.audio.play("cash")
		save_game()
		show_beach_shop()
	_btn(box, ("USAR roupa de praia" if p.outfit.get("bought_beach", false) else "Roupa de praia (short e chinelo) · $150") + (" ✓" if st == "beach" else ""), func(): wear.call("beach", 150))
	_btn(box, ("USAR roupa de mergulho" if p.outfit.get("bought_dive", false) else "Roupa de mergulho (fôlego ~4× maior) · $800") + (" ✓" if st == "dive" else ""), func(): wear.call("dive", 800))
	if st != "":
		_btn(box, "Voltar à roupa normal", func(): p.outfit.style = ""; p.rebuild_body(); c._equip(); save_game(); show_beach_shop())
	var has_h: bool = c.owned.get("harpoon", false)
	_btn(box, "Arpão (só funciona debaixo d'água) · $1200" if not has_h else "Arpão ✓ (comprado)", func():
		if main.money < 1200:
			main._msg("Dinheiro insuficiente", true)
			return
		main.money -= 1200
		c.owned["harpoon"] = true
		c.add_ammo("harpoon", 10)
		main.audio.play("cash")
		save_game()
		show_beach_shop(), not has_h)
	_btn(box, "Paraquedas (abre caindo do alto) · $500" if not main.has_chute else "Paraquedas ✓", func():
		if main.money < 500:
			main._msg("Dinheiro insuficiente", true)
			return
		main.money -= 500
		main.has_chute = true
		main.audio.play("cash")
		save_game()
		show_beach_shop(), not main.has_chute)
	_btn(box, "10 flechas de arpão · $80", func():
		if main.money < 80:
			main._msg("Dinheiro insuficiente", true)
			return
		main.money -= 80
		c.add_ammo("harpoon", 10)
		main.audio.play("cash")
		show_beach_shop(), has_h)
	_btn(box, "SAIR", _close)

func show_shop(kind: String) -> void:
	if kind == "clothes":
		_clothes_begin()
		return
	if kind == "guns":
		show_guns("pistol")
		return
	if kind == "guns_old":
		var box := _open("AMMU★NATION")
		_info(box, "Dinheiro: $%d" % main.money, Color(0.4, 1, 0.4))
		for it in GUNS:
			var owned: bool = main.combat.owned.get(it.id, false)
			var label: String = "%s — $%d" % [it.name, it.price]
			if owned and it.has("ammo"):
				label = "%s (já tem) — munição $%d" % [it.name, it.price / 4]
			_btn(box, label, func(): _buy_gun(it); show_shop("guns"), main.money >= (it.price / 4 if owned and it.has("ammo") else it.price))
		_btn(box, "SAIR", _close)
	else:
		var box := _open("CONCESSIONÁRIA")
		_info(box, "Dinheiro: $%d · cor escolhida abaixo" % main.money, Color(0.4, 1, 0.4))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		for i in COLORS.size():
			var cb := Button.new()
			cb.custom_minimum_size = Vector2(52, 52)
			var st := StyleBoxFlat.new()
			st.bg_color = COLORS[i]
			st.set_corner_radius_all(26)
			if i == car_color:
				st.border_color = Color(1, 0.85, 0.2)
				st.set_border_width_all(4)
			cb.add_theme_stylebox_override("normal", st)
			cb.add_theme_stylebox_override("hover", st)
			cb.add_theme_stylebox_override("pressed", st)
			cb.pressed.connect(func(): car_color = i; show_shop("cars"))
			row.add_child(cb)
		for it in CARS:
			_btn(box, "%s — $%d" % [it.name, it.price], func(): _buy_car(it), main.money >= it.price)
		_btn(box, "SAIR", _close)

# ---------------- loja de roupas (prova ao vivo no personagem) ----------------
const SHIRTS := ["216b42", "f2f2f0", "141416", "a3141a", "1d4fa8", "e0a020", "6b2c80", "d96aa0", "4f6b2a", "8a8f96"]
const PANTS := ["1f2945", "141416", "4a4f57", "6b5a3e", "2f4a2a", "e8e4da"]
const JACKETS := ["", "141416", "5a3a22", "263a5c", "7a1a1a", "3d4a2f", "b8b8b4"]
const HATC := ["1a1a1f", "a3141a", "1d4fa8", "e8e4da", "2f4a2a", "e0a020"]
const HAIRS := ["291a0f", "0d0d0d", "6b4a2a", "c9a25a", "8a8a8a", "9a3a1a"]
const CPRICE := {"shirt": 60, "pants": 80, "jacket": 220, "hat": 50, "hat_c": 0, "glasses": 40, "hair": 30,
	"top": 40, "jk": 90, "legs": 30, "shoes": 70, "shoe_c": 20, "mask": 120}
const SHOEC := ["141416", "f2f2f0", "a3141a", "1d4fa8", "6b4a2a", "e0a020", "3d4a2f"]
var _orig_outfit := {}
var _cam_saved := Transform3D()

func _clothes_begin() -> void:
	var p = main.player
	_orig_outfit = p.outfit.duplicate()
	_cam_saved = main.cam.global_transform
	_clothes_cam()
	_show_clothes()

## câmera de frente para o jogador, com ele no lado direito da tela
func _clothes_cam() -> void:
	var p = main.player
	var c: Camera3D = main.cam
	var f: Vector3 = c.global_position - p.global_position
	f.y = 0
	f = f.normalized() if f.length() > 0.1 else Vector3.BACK
	p.body.rotation.y = atan2(f.x, f.z)
	var base: Vector3 = p.global_position + Vector3(0, 1.0, 0)
	c.global_position = base + f * 3.1 + Vector3(0, 0.35, 0)
	var right: Vector3 = (-f).cross(Vector3.UP).normalized()
	c.look_at(base - right * 1.0, Vector3.UP)

func _outfit_cost() -> int:
	var o: Dictionary = main.player.outfit
	var t := 0
	for k in CPRICE:
		if str(o.get(k, "")) != str(_orig_outfit.get(k, "")):
			t += CPRICE[k]
	if str(o.hat_c) != str(_orig_outfit.hat_c) and int(o.hat) != 0 and str(o.hat) == str(_orig_outfit.hat):
		t += CPRICE.hat
	return t

func _set_outfit(k: String, v) -> void:
	var p = main.player
	p.outfit[k] = v
	if k == "mask":
		p.outfit.mask_on = true
	p.rebuild_body()
	main.combat._equip()
	_clothes_cam()
	_show_clothes()

func _swatches(box: Container, title: String, key: String, list: Array) -> void:
	_info(box, title, Color(0.95, 0.85, 0.5))
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	box.add_child(row)
	for hx in list:
		var b := Button.new()
		b.custom_minimum_size = Vector2(44, 44)
		var st := StyleBoxFlat.new()
		st.set_corner_radius_all(22)
		if hx == "":
			st.bg_color = Color(0.2, 0.2, 0.22)
			b.text = "✕"
		else:
			st.bg_color = Color.html(hx)
		if str(main.player.outfit.get(key, "")) == hx:
			st.border_color = Color(1, 0.85, 0.2)
			st.set_border_width_all(4)
		for sn in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(sn, st)
		b.pressed.connect(func(): _set_outfit(key, hx))
		row.add_child(b)

func _opts(box: Container, title: String, key: String, names: Array, values: Array) -> void:
	_info(box, title, Color(0.95, 0.85, 0.5))
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	box.add_child(row)
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.toggle_mode = true
		b.button_pressed = str(main.player.outfit.get(key, "")) == str(values[i])
		b.custom_minimum_size = Vector2(120, 46)
		b.add_theme_font_size_override("font_size", 20)
		var v = values[i]
		b.pressed.connect(func(): _set_outfit(key, v))
		row.add_child(b)

func _show_clothes() -> void:
	var box := _open("LOJA DE ROUPAS", true)
	var cost := _outfit_cost()
	_info(box, "Dinheiro: $%d · Total: $%d" % [main.money, cost], Color(0.4, 1, 0.4) if main.money >= cost else Color(1, 0.4, 0.4))
	var o: Dictionary = main.player.outfit
	if str(o.get("style", "")) != "":
		_btn(box, "Voltar à roupa normal (tirar praia/mergulho/farda/jaleco)", func(): _set_outfit("style", ""))
	# uniformes de trabalho (Lote 35): compra na hora; com eles, entrar numa viatura/ambulância libera o serviço
	var uni := func(style: String, price: int) -> void:
		if o.get("bought_" + style, false):
			price = 0
		if main.money < price:
			main._msg("Dinheiro insuficiente", true)
			return
		main.money -= price
		o["bought_" + style] = true
		o.style = style
		_orig_outfit["bought_" + style] = true
		_orig_outfit.style = style
		main.player.rebuild_body()
		main.combat._equip()
		if price > 0:
			main.audio.play("cash")
		save_game()
		_show_clothes()
	var stl: String = str(o.get("style", ""))
	_btn(box, ("VESTIR farda policial" if o.get("bought_cop", false) else "Farda policial · $1500 (serviço de policial)") + (" ✓" if stl == "cop" else ""), func(): uni.call("cop", 1500))
	_btn(box, ("VESTIR jaleco de médico" if o.get("bought_medic", false) else "Jaleco de médico · $1200 (serviço de socorrista)") + (" ✓" if stl == "medic" else ""), func(): uni.call("medic", 1200))
	_opts(box, "Parte de cima ($%d)" % CPRICE.top, "top", ["Camiseta", "Regata", "Blusa", "Moletom", "Polo"], [0, 1, 2, 3, 4])
	_swatches(box, "Cor da parte de cima ($%d)" % CPRICE.shirt, "shirt", SHIRTS)
	_swatches(box, "Jaqueta ($%d)" % CPRICE.jacket, "jacket", JACKETS)
	if str(o.jacket) != "":
		_opts(box, "Modelo da jaqueta ($%d)" % CPRICE.jk, "jk", ["Aberta", "Colete", "Fechada"], [0, 1, 2])
	_opts(box, "Pernas ($%d)" % CPRICE.legs, "legs", ["Calça", "Bermuda"], [0, 1])
	_swatches(box, "Cor da calça/bermuda ($%d)" % CPRICE.pants, "pants", PANTS)
	_opts(box, "Calçado ($%d)" % CPRICE.shoes, "shoes", ["Tênis", "Bota", "Chinelo", "Sapato"], [0, 1, 2, 3])
	_swatches(box, "Cor do calçado ($%d)" % CPRICE.shoe_c, "shoe_c", SHOEC)
	_opts(box, "Chapéu ($%d)" % CPRICE.hat, "hat", ["Nenhum", "Boné", "Touca", "Boné p/ trás", "Chapéu"], [0, 1, 2, 3, 4])
	if int(o.hat) != 0:
		_swatches(box, "Cor do chapéu", "hat_c", HATC)
	_opts(box, "Óculos ($%d)" % CPRICE.glasses, "glasses", ["Sem", "Escuros", "Redondos", "Aviador"], [0, 1, 2, 3])
	_opts(box, "Máscara ($%d)" % CPRICE.mask, "mask", ["Nenhuma", "Balaclava", "Bandana", "Caveira", "Cirúrgica"], [0, 1, 2, 3, 4])
	if int(o.mask) > 0:
		_info(box, "De máscara a polícia demora mais para te reconhecer (botão da máscara no topo põe/tira).", Color(0.7, 0.8, 0.9))
	_swatches(box, "Cabelo ($%d)" % CPRICE.hair, "hair", HAIRS)
	var buy := _btn(box, "COMPRAR ($%d)" % cost, _clothes_buy, cost > 0 and main.money >= cost)
	buy.custom_minimum_size.x = 420
	var ex := _btn(box, "SAIR SEM COMPRAR" if cost > 0 else "SAIR", _clothes_exit)
	ex.custom_minimum_size.x = 420

func _clothes_buy() -> void:
	var cost := _outfit_cost()
	if main.money < cost:
		return
	main.money -= cost
	_orig_outfit = main.player.outfit.duplicate()
	main.audio.play("cash")
	save_game()
	_show_clothes()

func _clothes_exit() -> void:
	var p = main.player
	if str(p.outfit) != str(_orig_outfit):
		p.outfit = _orig_outfit.duplicate()
		p.rebuild_body()
		main.combat._equip()
	main.cam.global_transform = _cam_saved
	_close()

func _buy_gun(it: Dictionary) -> void:
	var c = main.combat
	var id: String = it.id
	if id.begins_with("ammo_"):
		var w := id.substr(5)
		if main.money < it.price: return
		main.money -= it.price
		c.add_ammo(w, int(it.pack))
	elif id == "armor":
		if main.money < it.price: return
		main.money -= it.price
		main.armor = 100.0
	else:
		var owned: bool = c.owned.get(id, false)
		var price: int = it.price / 4 if owned else it.price
		if main.money < price: return
		main.money -= price
		c.owned[id] = true
		c.add_ammo(id, it.ammo)
		c.weapon = id
		c._equip()
	main.audio.play("cash")
	save_game()

func _buy_car(it: Dictionary) -> void:
	if main.money < it.price:
		return
	main.money -= it.price
	var col: Color = COLORS[car_color]
	main.owned_cars.append({"kind": it.id, "color": col.to_html()})
	main.spawn_owned_car(it.id, col, true)
	main.audio.play("cash")
	save_game()
	_close()
	main._msg("%s comprado! Está na rua em frente à loja." % it.name, true)

# ---------------- configurações e save ----------------
func _apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.001, settings.volume / 100.0)))
	if main:
		main.apply_settings(settings)
	var f := FileAccess.open(SETS, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))

func _load_settings() -> void:
	if FileAccess.file_exists(SETS):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SETS))
		if d is Dictionary:
			for k in d:
				settings[k] = d[k]
	settings.quality = int(settings.quality)
	settings.volume = int(settings.volume)
	# Lote 49: vsync volta a DESLIGADO uma vez para quem já tinha configuração salva
	# (com vsync o celular trava em 60/30/20/15 FPS). Depois a escolha do jogador vale.
	if not settings.has("vsync49"):
		settings.vsync = false
		settings.vsync49 = true

func apply_now() -> void:
	_apply()

func save_game() -> void:
	var c = main.combat
	var d := {"money": main.money, "armor": main.armor, "owned": c.owned, "ammo": c.ammo, "wmods": c.wmods, "vsel": c.vsel, "vown": c.vown, "banana": c.banana, "weapon": c.weapon, "cars": main.owned_cars, "my_mods": main.my_car_mods, "uber_pts": main.uber_pts, "chute": main.has_chute, "pois": main.hud.map_pois.map(func(v): return [v.x, v.z]), "outfit": main.player.outfit, "time": main.tod,
		"estate": main.estate.to_dict() if main.estate else {},
		"coll": main.collect.to_dict() if main.collect else {},
		"fit": main.places.to_dict() if main.places else {},
		"saved_at": Time.get_unix_time_from_system(), "play_s": main.play_s}
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))

func load_save() -> Dictionary:
	return slot_info(slot)

# ---------------------------------------------------------------- casa segura: dormir (salva e passa o tempo)
func show_sleep() -> void:
	var box := _open("DORMIR")
	_info(box, "Dormir recupera a vida e salva o jogo. Acordar:", Color(0.85, 0.9, 1.0))
	for opt in [["De manhã (07:00)", 7.0], ["À tarde (14:00)", 14.0], ["À noite (20:00)", 20.0]]:
		var hour: float = opt[1]
		_btn(box, opt[0], func(): _close(); main.sleep_until(hour))
	_btn(box, "CANCELAR", _close)

# ---------------------------------------------------------------- oficina tuning: pintura e conserto
const TUNE_COLORS := [["Preto", Color(0.03, 0.03, 0.035)], ["Branco", Color(0.92, 0.92, 0.93)], ["Vermelho", Color(0.7, 0.03, 0.03)], ["Azul", Color(0.06, 0.2, 0.6)],
	["Verde", Color(0.05, 0.4, 0.15)], ["Amarelo", Color(0.95, 0.75, 0.05)], ["Laranja", Color(0.95, 0.4, 0.05)], ["Roxo", Color(0.35, 0.08, 0.5)], ["Prata", Color(0.6, 0.62, 0.65)], ["Rosa", Color(0.95, 0.4, 0.65)]]
const TN := preload("res://scripts/tuning.gd")
var _tune_old := {}
var _tune_new := {}
var _tune_cat := ""
var _tune_car = null

## abre a oficina (chamado pelo main quando o carro termina de entrar)
func show_tuning() -> void:
	var c = main.player.vehicle
	if c == null:
		return
	_tune_car = c
	_tune_old = c.mods.duplicate()
	_tune_new = c.mods.duplicate()
	_tune_cat = ""
	_tune_panel()

func _tune_panel() -> void:
	var c = _tune_car
	# guarda a rolagem: o painel é refeito a cada toque e voltava para o topo
	var prev_scroll := 0
	if overlay and _scrolls.size() > 0 and is_instance_valid(_scrolls[-1]):
		prev_scroll = _scrolls[-1].scroll_vertical
	var box := _open("OFICINA TUNING", true)
	var sc_now: ScrollContainer = _scrolls[-1]
	(func(): if is_instance_valid(sc_now): sc_now.scroll_vertical = prev_scroll).call_deferred()
	var tip := _info(box, "Arraste o dedo fora do painel para girar a câmera (pinça = zoom)", Color(0.7, 0.7, 0.75))
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(430, 0)
	tip.add_theme_font_size_override("font_size", 16)
	var cost: int = TN.cost(_tune_old, _tune_new)
	_info(box, "Dinheiro: $%d   ·   Alterações: $%d" % [main.money, cost], Color(0.4, 1, 0.4) if main.money >= cost else Color(1, 0.4, 0.3))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var hpv: float = c.get("hp") if c.get("hp") != null else 100.0
	var rb := Button.new()
	rb.text = "Consertar $150 (%d%%)" % int(clampf(hpv, 0.0, 100.0))
	rb.custom_minimum_size = Vector2(180, 54)
	rb.add_theme_font_size_override("font_size", 18)
	rb.disabled = main.money < 150 or hpv >= 99.9
	rb.pressed.connect(func():
		if main.money >= 150:
			main.money -= 150
			main.repair_vehicle(c)
			main.audio.play("cash")
			_tune_panel())
	row.add_child(rb)
	for cat in TN.cats_for(c):
		var info: Dictionary = TN.CATS[cat]
		var cur = _tune_new.get(cat, 0 if cat != "paint" else "")
		var label: String = info.name
		if cat != "paint":
			label += ":  " + info.opts[int(cur)]
		var b := _btn(box, ("▼ " if _tune_cat == cat else "▶ ") + label, func():
			_tune_cat = "" if _tune_cat == cat else cat
			_tune_panel())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(440, 52)
		b.add_theme_font_size_override("font_size", 21)
		if _tune_cat != cat:
			continue
		if cat == "paint":
			var grid := GridContainer.new()
			grid.columns = 5
			grid.add_theme_constant_override("h_separation", 8)
			grid.add_theme_constant_override("v_separation", 8)
			box.add_child(grid)
			for tc in TUNE_COLORS:
				var pb := Button.new()
				pb.custom_minimum_size = Vector2(80, 54)
				var sb := StyleBoxFlat.new()
				sb.bg_color = tc[1]
				sb.set_corner_radius_all(8)
				sb.border_color = Color(1, 0.85, 0.3) if str(cur) == tc[1].to_html() else Color(1, 1, 1, 0.5)
				sb.set_border_width_all(4 if str(cur) == tc[1].to_html() else 2)
				for st in ["normal", "hover", "pressed"]:
					pb.add_theme_stylebox_override(st, sb)
				var col: Color = tc[1]
				pb.pressed.connect(func(): _tune_set("paint", col.to_html()))
				grid.add_child(pb)
			_info(box, "Pintura: $%d" % TN.price("paint", 0), Color(1, 0.85, 0.4))
			_tune_buy_btn(box, cat)
			continue
		for i in info.opts.size():
			var owned: bool = int(_tune_old.get(cat, 0)) == i
			var txt: String = ("   ✓ " if int(cur) == i else "      ") + info.opts[i]
			if i > 0 and not owned:
				txt += "   $%d" % TN.price(cat, i)
			elif owned:
				txt += "   (instalado)"
			var ob := _btn(box, txt, func(): _tune_set(cat, i))
			ob.alignment = HORIZONTAL_ALIGNMENT_LEFT
			ob.custom_minimum_size = Vector2(440, 46)
			ob.add_theme_font_size_override("font_size", 19)
		_tune_buy_btn(box, cat)
	_btn(box, "COMPRAR TUDO ($%d)" % cost, func():
		var cc: int = TN.cost(_tune_old, _tune_new)
		if main.money >= cc:
			main.money -= cc
			_tune_old = _tune_new.duplicate()
			main.save_mods(_tune_car)
			if cc > 0:
				main.audio.play("cash")
			_tune_panel(), cost > 0 and main.money >= cost)
	_btn(box, "SAIR DA OFICINA (desfaz o que não foi comprado)", func():
		TN.apply(_tune_car, _tune_old)
		_close()
		main.end_tuning())

## escolher uma opção só mostra no carro (prévia); este botão compra só a peça desta categoria
func _tune_buy_btn(box: VBoxContainer, cat: String) -> void:
	var cur = _tune_new.get(cat, 0 if cat != "paint" else "")
	var old = _tune_old.get(cat, 0 if cat != "paint" else "")
	if str(cur) == str(old):
		_info(box, "Toque numa opção para ver no carro antes de comprar", Color(0.7, 0.7, 0.72))
		return
	var p: int = TN.price(cat, cur) if cat != "paint" else TN.price("paint", 0)
	var b := _btn(box, "COMPRAR ESTA PEÇA ($%d)" % p, func():
		if main.money >= p:
			main.money -= p
			_tune_old[cat] = cur
			main.save_mods(_tune_car)
			if p > 0:
				main.audio.play("cash")
			_tune_panel(), main.money >= p)
	b.add_theme_color_override("font_color", Color(0.4, 1, 0.4))

func _tune_set(cat: String, v) -> void:
	if _tune_car == null or not is_instance_valid(_tune_car):
		return
	_tune_new[cat] = v
	TN.apply(_tune_car, _tune_new)
	# Lote 46: furadeira ao montar a peça (pintura = spray, sem furadeira)
	if cat != "paint":
		main.audio.play("drill", null, -4.0)
	else:
		main.audio.play("swoosh", null, -2.0)
	_tune_panel()

# ---------------------------------------------------------------- AMMU★NATION nova: prévia 3D + estatísticas
const W := preload("res://scripts/weapons.gd")
const GUN_LIST := ["pistol", "smg", "shotgun", "rifle", "sniper", "rpg", "grenade", "molotov"]
var _gun_sel := "pistol"
var _gun_custom := false
var _wm_preview := {}

func _gun_item(id: String) -> Dictionary:
	for it in GUNS:
		if it.id == id:
			return it
	return {}

func _ammo_item(id: String) -> Dictionary:
	for it in GUNS:
		if it.id == "ammo_" + id:
			return it
	return {}

var _gun_lsc: ScrollContainer = null
var _gun_rsc: ScrollContainer = null
## volta a rolagem depois que o conteúdo novo tem tamanho (2 quadros)
func _restore_scroll(sc: ScrollContainer, v: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(sc):
		sc.scroll_vertical = v

func show_guns(sel: String) -> void:
	# a rolagem das duas colunas fica onde estava (antes, comprar algo voltava a tela para cima)
	var keep := [-1, -1]
	if overlay != null and is_instance_valid(_gun_lsc) and is_instance_valid(_gun_rsc):
		keep = [_gun_lsc.scroll_vertical, _gun_rsc.scroll_vertical if _gun_sel == sel else 0]
	_scrolls = _scrolls.filter(func(x): return is_instance_valid(x))
	_close()
	_gun_sel = sel
	get_tree().paused = true
	overlay = ColorRect.new()
	overlay.color = Color(0.02, 0.02, 0.03, 0.88)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var mc := MarginContainer.new()
	mc.set_anchors_preset(Control.PRESET_FULL_RECT)
	for k in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(k, 24)
	overlay.add_child(mc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 22)
	mc.add_child(hb)
	var c = main.combat
	# ---- lista à esquerda
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size = Vector2(392, 0)
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	hb.add_child(lsc)
	_scrolls.append(lsc)
	_gun_lsc = lsc
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	left.add_theme_constant_override("separation", 8)
	lsc.add_child(left)
	var t := Label.new()
	t.text = "AMMU★NATION"
	t.add_theme_font_size_override("font_size", 40)
	t.add_theme_color_override("font_color", Color(1, 0.25, 0.2))
	left.add_child(t)
	_info(left, "Dinheiro: $%d" % main.money, Color(0.4, 1, 0.4))
	for id in GUN_LIST:
		var it := _gun_item(id)
		var owned: bool = c.owned.get(id, false)
		var b := Button.new()
		b.text = "%s   %s" % [it.name, "✓ SUA" if owned else "$%d" % it.price]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(380, 54)
		b.add_theme_font_size_override("font_size", 22)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.6, 0.12, 0.1, 0.95) if id == sel else Color(0.12, 0.13, 0.16, 0.95)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(func(): _gun_custom = false; show_guns(id))
		left.add_child(b)
	var arm: Dictionary = _gun_item("armor")
	_btn(left, "Colete à prova de balas — $%d" % arm.price, func(): _buy_gun(arm); show_guns(_gun_sel), main.money >= arm.price and main.armor < 99.0).custom_minimum_size = Vector2(380, 54)
	_btn(left, "SAIR", _close).custom_minimum_size = Vector2(380, 54)
	# ---- detalhe à direita: prévia 3D girando e estatísticas
	var rsc := ScrollContainer.new()
	rsc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	hb.add_child(rsc)
	_scrolls.append(rsc)
	_gun_rsc = rsc
	if keep[0] >= 0:
		_restore_scroll(lsc, int(keep[0]))
		_restore_scroll(rsc, int(keep[1]))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	rsc.add_child(right)
	var svc := SubViewportContainer.new()
	svc.custom_minimum_size = Vector2(560, 260)
	svc.stretch = true
	right.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = false
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(sv)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0.15, 1.6)
	cam.fov = 40.0
	sv.add_child(cam)
	var l1 := DirectionalLight3D.new()
	l1.rotation_degrees = Vector3(-40, 30, 0)
	l1.light_energy = 1.6
	sv.add_child(l1)
	var l2 := OmniLight3D.new()
	l2.position = Vector3(-1.2, 0.8, 1.2)
	l2.light_energy = 1.4
	l2.omni_range = 6.0
	sv.add_child(l2)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.21, 0.25)
	we.environment = env
	sv.add_child(we)
	var pivot := Node3D.new()
	sv.add_child(pivot)
	var gmods: Dictionary = (_wm_preview if not _wm_preview.is_empty() else c.wm(sel)).duplicate()
	gmods["v"] = c.vid(sel)
	var gun: Node3D = W.gun_mesh(sel, gmods)
	var length: float = {"pistol": 0.3, "smg": 0.5, "shotgun": 0.95, "rifle": 1.05, "sniper": 1.15, "rpg": 1.15, "grenade": 0.15, "molotov": 0.15}[sel]
	gun.scale = Vector3.ONE * (1.25 / length if not sel in ["grenade", "molotov"] else 4.0)
	# no modelo o cano é −Y e o cabo é −Z: cano para +X e cabo para baixo, centralizado
	gun.basis = Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)).scaled(gun.scale)
	var holder := Node3D.new()
	holder.rotation.x = 0.2
	holder.add_child(gun)
	gun.position = Vector3(-length * gun.scale.x * 0.45, 0.05, 0) if not sel in ["grenade", "molotov"] else Vector3.ZERO
	pivot.add_child(holder)
	var tw := pivot.create_tween().set_loops()
	pivot.rotation.y = -0.5
	tw.tween_property(pivot, "rotation:y", TAU - 0.5, 8.0).from(-0.5)
	# nome e estatísticas (do modelo em uso)
	var d: Dictionary = c.wd(sel)
	var nm := Label.new()
	nm.text = d.name
	nm.add_theme_font_size_override("font_size", 34)
	nm.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	right.add_child(nm)
	if _gun_custom and c.owned.get(sel, false):
		_gun_custom_panel(right, sel)
		return
	var pel: int = d.get("pellets", 1)
	var stats := [["Dano", minf(1.0, d.dmg * pel / 200.0), "%d" % int(d.dmg * pel)],
		["Cadência", minf(1.0, (1.0 / d.rate) / 12.0), "%.1f tiros/s" % (1.0 / d.rate)],
		["Recuo", minf(1.0, c.RECOIL.get(sel, 0.0) * c.vmult(sel, "recoil")), "%d%%" % int(c.RECOIL.get(sel, 0.0) * c.vmult(sel, "recoil") * 100.0)],
		["Recarga", minf(1.0, c.RELOAD.get(sel, 0.0) * c.vmult(sel, "reload") / 3.0), "%.1f s" % (c.RELOAD.get(sel, 0.0) * c.vmult(sel, "reload"))],
		["Alcance", minf(1.0, d.range / 140.0), "%d m" % int(d.range)],
		["Pente", minf(1.0, (c.mag_of(sel) if c.MAG.has(sel) else 1) / 30.0), "%d" % (c.mag_of(sel) if c.MAG.has(sel) else 1)]]
	for st in stats:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		right.add_child(row)
		var lb := Label.new()
		lb.text = st[0]
		lb.custom_minimum_size = Vector2(130, 0)
		lb.add_theme_font_size_override("font_size", 22)
		row.add_child(lb)
		var bar := Control.new()
		bar.custom_minimum_size = Vector2(300, 18)
		row.add_child(bar)
		var bg := ColorRect.new()
		bg.color = Color(0.2, 0.2, 0.24)
		bg.size = Vector2(300, 18)
		bar.add_child(bg)
		var fg := ColorRect.new()
		fg.color = Color(1, 0.35, 0.25).lerp(Color(1, 0.8, 0.2), st[1])
		fg.size = Vector2(300.0 * clampf(st[1], 0.03, 1.0), 18)
		bar.add_child(fg)
		var vl := Label.new()
		vl.text = st[2]
		vl.add_theme_font_size_override("font_size", 20)
		vl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
		row.add_child(vl)
	var have: int = c.ammo.get(sel, 0)
	var mx: int = c.MAX_AMMO.get(sel, 0)
	_info(right, "Munição: %d / %d (máximo)" % [have, mx], Color(0.75, 0.85, 1.0))
	var it2 := _gun_item(sel)
	var owned2: bool = c.owned.get(sel, false)
	if not owned2:
		_btn(right, "COMPRAR %s — $%d" % [it2.name.to_upper(), it2.price], func(): _buy_gun(it2); show_guns(sel), main.money >= it2.price)
	var am := _ammo_item(sel)
	if not am.is_empty() and owned2:
		_btn(right, "%s — $%d" % [am.name, am.price], func(): _buy_gun(am); show_guns(sel), main.money >= am.price and have < mx)
	elif sel in ["grenade", "molotov"] and owned2:
		_btn(right, ("Mais granadas (+5) — $%d" if sel == "grenade" else "Mais molotovs (+5) — $%d") % it2.price, func():
			if main.money >= it2.price and have < mx:
				main.money -= it2.price
				c.add_ammo(sel, 5)
				main.audio.play("cash")
			show_guns(sel), main.money >= it2.price and have < mx)
	# modelos da classe (9mm, .40, revólver, Desert Eagle...): comprar e escolher qual usar
	var vs: Array = W.variants(sel)
	if owned2 and vs.size() > 1 and sel != "grenade":
		_info(right, "MODELOS · na roleta, deslize o dedo na arma para trocar", Color(1, 0.85, 0.3))
		var vrow := HFlowContainer.new()
		vrow.add_theme_constant_override("h_separation", 6)
		vrow.add_theme_constant_override("v_separation", 6)
		right.add_child(vrow)
		for v in vs:
			var vid0: String = v.id
			var have_v: bool = c.owned_variants(sel).has(vid0)
			if v.get("secret", false) and not have_v:
				continue           # arma secreta não aparece na loja
			var vb := Button.new()
			vb.custom_minimum_size = Vector2(250, 50)
			vb.add_theme_font_size_override("font_size", 18)
			if have_v:
				vb.text = v.name + ("  · EM USO" if c.vid(sel) == vid0 else "  · USAR")
				vb.disabled = c.vid(sel) == vid0
				vb.pressed.connect(func(): c.set_variant(sel, vid0); show_guns(sel))
			else:
				vb.text = "%s · $%d" % [v.name, int(v.price)]
				vb.disabled = main.money < int(v.price)
				vb.pressed.connect(func():
					if main.money < int(v.price):
						return
					main.money -= int(v.price)
					var ow: Array = c.vown.get(sel, [])
					ow.append(vid0)
					c.vown[sel] = ow
					c.set_variant(sel, vid0)
					main.audio.play("cash")
					save_game()
					show_guns(sel))
			vrow.add_child(vb)
	var can_mod := false
	for mk in W.MOD_OK:
		if W.mod_ok(sel, mk):
			can_mod = true
	if owned2 and can_mod:
		_btn(right, "PERSONALIZAR ARMA", func(): _gun_custom = true; show_guns(sel))

## personalização: cor, pintura especial, mira, silenciador e pente estendido (compra na hora,
## a prévia gira com a peça nova)
func _gun_custom_panel(right: VBoxContainer, sel: String) -> void:
	var c = main.combat
	var m: Dictionary = c.wm(sel).duplicate()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 330)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	right.add_child(sc)
	_scrolls.append(sc)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	sc.add_child(box)
	_info(box, "Dinheiro: $%d" % main.money, Color(0.4, 1, 0.4))
	var apply := func(nm: Dictionary, price: int) -> void:
		if main.money < price:
			return
		main.money -= price
		c.wmods[sel] = nm
		main.audio.play("cash")
		if c.weapon == sel:
			c._equip()
		if c.MAG.has(sel):
			c.clip[sel] = mini(c._clip(sel), c.mag_of(sel))
		save_game()
		show_guns(sel)
	if W.mod_ok(sel, "color"):
		_info(box, "%s — $%d" % [W.MOD_NAME.color, W.MOD_PRICE.color], Color(1, 0.85, 0.4))
		var grid := GridContainer.new()
		grid.columns = 4
		box.add_child(grid)
		for cc in W.COLORS:
			var hx: String = (cc[1] as Color).to_html(false)
			var cur: bool = str(m.get("color", "")) == hx and int(m.get("skin", 0)) == 0
			var b := Button.new()
			b.text = ("✓ " if cur else "") + cc[0]
			b.custom_minimum_size = Vector2(128, 46)
			b.add_theme_font_size_override("font_size", 17)
			var sb := StyleBoxFlat.new()
			sb.bg_color = (cc[1] as Color).darkened(0.1)
			sb.set_corner_radius_all(6)
			b.add_theme_stylebox_override("normal", sb)
			b.add_theme_color_override("font_color", Color.WHITE if (cc[1] as Color).get_luminance() < 0.55 else Color.BLACK)
			b.disabled = cur or main.money < W.MOD_PRICE.color
			b.pressed.connect(func():
				var nm2: Dictionary = m.duplicate()
				nm2["color"] = hx
				nm2["skin"] = 0
				apply.call(nm2, W.MOD_PRICE.color))
			grid.add_child(b)
	if W.mod_ok(sel, "skin"):
		_info(box, "%s — $%d" % [W.MOD_NAME.skin, W.MOD_PRICE.skin], Color(1, 0.85, 0.4))
		var grid2 := GridContainer.new()
		grid2.columns = 3
		box.add_child(grid2)
		for si in range(1, W.SKINS.size()):
			var cur2: bool = int(m.get("skin", 0)) == si
			var b2 := Button.new()
			b2.text = ("✓ " if cur2 else "") + W.SKINS[si]
			b2.custom_minimum_size = Vector2(170, 46)
			b2.add_theme_font_size_override("font_size", 18)
			b2.disabled = cur2 or main.money < W.MOD_PRICE.skin
			var sk: int = si
			b2.pressed.connect(func():
				var nm3: Dictionary = m.duplicate()
				nm3["skin"] = sk
				apply.call(nm3, W.MOD_PRICE.skin))
			grid2.add_child(b2)
	for part in ["scope", "sil", "mag"]:
		if not W.mod_ok(sel, part):
			continue
		var have_p: bool = m.get(part, false)
		var bought: bool = m.get(part + "_b", false)
		var desc: String = {"scope": "mais zoom na mira", "sil": "tiro abafado: a polícia e as pessoas quase não percebem", "mag": "pente com ~70% mais balas"}[part]
		var label: String
		var price: int = 0 if bought else W.MOD_PRICE[part]
		if have_p:
			label = "✓ %s instalado(a) — remover" % W.MOD_NAME[part]
		elif bought:
			label = "%s — instalar (já comprado)" % W.MOD_NAME[part]
		else:
			label = "%s — $%d" % [W.MOD_NAME[part], price]
		var pt: String = part
		var bb := _btn(box, label, func():
			var nm4: Dictionary = m.duplicate()
			nm4[pt] = not have_p
			nm4[pt + "_b"] = true
			apply.call(nm4, 0 if (have_p or bought) else W.MOD_PRICE[pt]), have_p or bought or main.money >= price)
		bb.custom_minimum_size = Vector2(520, 50)
		_info(box, desc, Color(0.7, 0.75, 0.8))
	_btn(right, "VOLTAR", func(): _gun_custom = false; show_guns(sel)).custom_minimum_size = Vector2(520, 50)
