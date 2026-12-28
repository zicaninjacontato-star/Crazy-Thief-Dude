extends CanvasLayer
## Celular do jogador (botão no topo da tela):
##   Câmera  — modo foto: esconde o HUD, botão de disparo; a foto vai para user://photos/
##   Galeria — miniaturas das fotos; toque para ver grande; apagar
##   Telefone — teclado: 190 polícia vem até você · 192 ambulância vem e cura · 666 (raramente atende…)
##   Uber    — pedir um carro até um destino · trabalhar de Uber com o carro em que está

const DIR := "user://photos"

var main: Node3D
var _root: Control = null
var _shot_ui: Control = null
var _num := ""
var _disp: Label = null
var _view_tex: TextureRect = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 12

# ---------------------------------------------------------------- andar com o celular aberto
## joystick próprio no canto de baixo à esquerda (o HUD fica bloqueado com o celular aberto)
var joy := Vector2.ZERO
var _jid := -1                  # índice do toque (-2 = mouse no PC)
var _jc := Vector2.ZERO
var _jui: Control = null
var _hide_joy := false
func _joy_zone(p: Vector2) -> bool:
	var s := get_viewport().get_visible_rect().size
	if main and main.hud.visible:
		return p.distance_to(main.hud.joy_home(s)) < 170.0 or (p.x < s.x * 0.36 and p.y > s.y * 0.5)
	return p.x < s.x * 0.36 and p.y > s.y * 0.42

func _input(e: InputEvent) -> void:
	if not is_open():
		if _jid != -1:
			_jid = -1
			joy = Vector2.ZERO
		return
	var R: float = main.hud.R * float(main.hud._ov("joy")[2])
	if e is InputEventScreenTouch:
		if e.pressed and _jid == -1 and _joy_zone(e.position):
			_jid = e.index
			_jc = e.position
			joy = Vector2.ZERO
			get_viewport().set_input_as_handled()
		elif not e.pressed and e.index == _jid:
			_jid = -1
			joy = Vector2.ZERO
			get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and e.index == _jid:
		joy = ((e.position - _jc) / R).limit_length(1.0)
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag and main.phone_cam != 0 and _shot_ui != null:
		# 2º dedo (multitoque): gira a câmera enquanto o outro dedo anda
		_rot(e.relative)
	elif e is InputEventMouseButton and e.device != InputEvent.DEVICE_ID_EMULATION and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and _jid == -1 and _joy_zone(e.position):
			_jid = -2
			_jc = e.position
			get_viewport().set_input_as_handled()
		elif not e.pressed and _jid == -2:
			_jid = -1
			joy = Vector2.ZERO
	elif e is InputEventMouseMotion and _jid == -2 and e.device != InputEvent.DEVICE_ID_EMULATION:
		joy = ((e.position - _jc) / R).limit_length(1.0)
	if _jui:
		_jui.queue_redraw()

func _joy_draw() -> void:
	if not is_open() or main.hud.visible or _hide_joy:
		return
	# (Lote 60) no visor da câmera o analógico só aparece enquanto o dedo está nele
	if _shot_ui != null and _jid == -1:
		return
	var s := get_viewport().get_visible_rect().size
	var c: Vector2 = _jc if _jid != -1 else main.hud.joy_home(s)
	_jui.draw_circle(c, 90.0, Color(1, 1, 1, 0.12))
	_jui.draw_arc(c, 90.0, 0, TAU, 40, Color(1, 1, 1, 0.45), 3.0)
	_jui.draw_circle(c + joy * 90.0, 36.0, Color(1, 1, 1, 0.55))

func _ensure_joy_ui() -> void:
	if _jui == null:
		_jui = Control.new()
		_jui.set_anchors_preset(Control.PRESET_FULL_RECT)
		_jui.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_jui.draw.connect(_joy_draw)
		add_child(_jui)
	move_child(_jui, get_child_count() - 1)
	_jui.queue_redraw()

func _process(_dt: float) -> void:
	if _jui:
		_jui.visible = is_open() and not main.hud.visible and not _hide_joy

func is_open() -> bool:
	return _root != null or _shot_ui != null

func close() -> void:
	if _root:
		_root.queue_free()
		_root = null
	if _shot_ui:
		_shot_ui.queue_free()
		_shot_ui = null
		main.hud.visible = true
		main.phone_cam = 0
		main.phone_zoom = 1.0
		if main.player.body and is_instance_valid(main.player.body):
			main.player.body.arm_pose = ""
			main.player.body.hide_gun = false
	get_tree().paused = false

# ---------------------------------------------------------------- moldura
func _frame(title: String) -> VBoxContainer:
	if _root:
		_root.queue_free()
	# o jogo continua rodando com o celular aberto (pedido do usuário); o HUD fica bloqueado
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_ensure_joy_ui.call_deferred()
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and not _joy_zone(e.position): close())
	_root.add_child(dim)
	var s := get_viewport().get_visible_rect().size
	var h := minf(s.y - 30.0, 700.0)
	var w := h * 0.52
	var body := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.08)
	sb.set_corner_radius_all(34)
	sb.border_color = Color(0.25, 0.25, 0.28)
	sb.set_border_width_all(6)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 30
	sb.content_margin_bottom = 26
	body.add_theme_stylebox_override("panel", sb)
	body.position = Vector2(s.x - w - 60.0, (s.y - h) * 0.5)
	body.size = Vector2(w, h)
	body.custom_minimum_size = Vector2(w, h)
	_root.add_child(body)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	body.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var clock := Label.new()
	clock.text = "%02d:%02d" % [int(main.tod), int(fmod(main.tod, 1.0) * 60.0)]
	clock.add_theme_font_size_override("font_size", 18)
	clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(clock)
	var bat := Label.new()
	bat.text = "87%"
	bat.add_theme_font_size_override("font_size", 16)
	top.add_child(bat)
	var t := Label.new()
	t.text = title
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 28)
	t.add_theme_color_override("font_color", Color(1, 1, 1))
	v.add_child(t)
	return v

func _app_btn(box: Container, txt: String, col: Color, cb: Callable, h := 64.0) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(0, h)
	b.add_theme_font_size_override("font_size", 22)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(16)
	b.add_theme_stylebox_override("normal", sb)
	var sh: StyleBoxFlat = sb.duplicate()
	sh.bg_color = col.lightened(0.15)
	b.add_theme_stylebox_override("hover", sh)
	b.add_theme_stylebox_override("pressed", sh)
	b.pressed.connect(cb)
	box.add_child(b)
	return b

func _label(box: Container, txt: String, size := 18, col := Color(0.8, 0.8, 0.85)) -> Label:
	var l := Label.new()
	l.text = txt
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	box.add_child(l)
	return l

# ---------------------------------------------------------------- tela inicial
func open_home() -> void:
	if main.combat.dead or main.vehanim.busy() or main.player.swimming:
		return
	var v := _frame("")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	for a in [["CÂMERA", Color(0.25, 0.25, 0.3), open_camera], ["GALERIA", Color(0.55, 0.3, 0.65), open_gallery],
			["TELEFONE", Color(0.15, 0.55, 0.25), open_dialer], ["UBER", Color(0.08, 0.08, 0.08), open_uber],
			["GARAGEM", Color(0.7, 0.4, 0.08), open_garage], ["ANOTAÇÕES", Color(0.85, 0.7, 0.15), open_notes]]:
		var b := _app_btn(grid, a[0], a[1], a[2], 120.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	_app_btn(v, "FECHAR", Color(0.2, 0.2, 0.22), close, 52.0)

# ---------------------------------------------------------------- câmera
func open_camera() -> void:
	close()
	main.hud.visible = false
	_shot_ui = Control.new()
	_shot_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shot_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shot_ui)
	var s := get_viewport().get_visible_rect().size
	# moldura de visor
	for r in [Rect2(40, 40, 60, 6), Rect2(40, 40, 6, 60), Rect2(s.x - 100, 40, 60, 6), Rect2(s.x - 46, 40, 6, 60),
			Rect2(40, s.y - 46, 60, 6), Rect2(40, s.y - 100, 6, 60), Rect2(s.x - 100, s.y - 46, 60, 6), Rect2(s.x - 46, s.y - 100, 6, 60)]:
		var c := ColorRect.new()
		c.color = Color(1, 1, 1, 0.8)
		c.position = r.position
		c.size = r.size
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shot_ui.add_child(c)
	var shoot := Button.new()
	shoot.text = "FOTO"
	shoot.add_theme_font_size_override("font_size", 26)
	shoot.size = Vector2(120, 120)
	shoot.position = Vector2(s.x - 205, s.y * 0.5 - 60)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.85)
	sb.set_corner_radius_all(60)
	shoot.add_theme_stylebox_override("normal", sb)
	shoot.add_theme_stylebox_override("hover", sb)
	shoot.add_theme_stylebox_override("pressed", sb)
	shoot.add_theme_color_override("font_color", Color(0.9, 0.15, 0.15))
	shoot.pressed.connect(_take_photo)
	_shot_ui.add_child(shoot)
	var back := Button.new()
	back.text = "SAIR"
	back.add_theme_font_size_override("font_size", 24)
	back.position = Vector2(60, 60)
	back.pressed.connect(close)
	_shot_ui.add_child(back)
	# visão dos olhos do personagem / selfie, e poses para a foto
	main.phone_cam = 1
	_pose_i = 0
	_ensure_joy_ui.call_deferred()
	var area := Control.new()       # arrastar o dedo gira a câmera
	area.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.mouse_filter = Control.MOUSE_FILTER_PASS
	area.gui_input.connect(_drag)
	_shot_ui.add_child(area)
	_shot_ui.move_child(area, 0)
	var flip := Button.new()
	flip.text = "SELFIE"
	flip.add_theme_font_size_override("font_size", 22)
	flip.custom_minimum_size = Vector2(150, 56)
	flip.position = Vector2(s.x - 290, s.y * 0.5 - 140)
	flip.pressed.connect(func():
		main.phone_cam = 2 if main.phone_cam == 1 else 1
		flip.text = "OLHOS" if main.phone_cam == 2 else "SELFIE"
		_apply_pose())
	_shot_ui.add_child(flip)
	var pose := Button.new()
	pose.text = "POSE: " + POSES[0][1]
	pose.add_theme_font_size_override("font_size", 20)
	pose.custom_minimum_size = Vector2(220, 56)
	pose.position = Vector2(s.x - 470, s.y - 120)      # canto de baixo à esquerda fica para o joystick
	pose.pressed.connect(func():
		_pose_i = (_pose_i + 1) % POSES.size()
		pose.text = "POSE: " + POSES[_pose_i][1]
		_apply_pose())
	_shot_ui.add_child(pose)
	_apply_pose()
	# zoom: barra vertical à direita + botões − / + (1× a 8×)
	main.phone_zoom = 1.0
	var zl := Label.new()
	zl.text = "1.0×"
	zl.add_theme_font_size_override("font_size", 22)
	zl.position = Vector2(s.x - 62, s.y * 0.5 - 250)
	var zs := VSlider.new()
	zs.min_value = 1.0
	zs.max_value = 8.0
	zs.step = 0.1
	zs.value = 1.0
	zs.position = Vector2(s.x - 60, s.y * 0.5 - 210)
	zs.size = Vector2(44, 250)
	zs.value_changed.connect(func(v: float):
		main.phone_zoom = v
		zl.text = "%.1f×" % v)
	for pr in [["+", -260, 1.0], ["−", 50, -1.0]]:
		var zb := Button.new()
		zb.text = pr[0]
		zb.add_theme_font_size_override("font_size", 30)
		zb.custom_minimum_size = Vector2(56, 52)
		zb.position = Vector2(s.x - 66, s.y * 0.5 + pr[1] - (36 if pr[2] > 0 else 0))
		var stp: float = pr[2]
		zb.pressed.connect(func(): zs.value = clampf(zs.value * (1.5 if stp > 0 else 1.0 / 1.5), 1.0, 8.0))
		_shot_ui.add_child(zb)
	_shot_ui.add_child(zs)
	_shot_ui.add_child(zl)
	var gal := Button.new()
	gal.text = "Galeria"
	gal.add_theme_font_size_override("font_size", 22)
	gal.position = Vector2(s.x - 275, s.y * 0.5 + 80)
	gal.pressed.connect(func(): close(); open_gallery())
	_shot_ui.add_child(gal)

const POSES := [["", "natural"], ["peace", "paz e amor"], ["flex", "muque"], ["wave", "tchau"], ["point", "apontando"], ["crossed", "braços cruzados"], ["cheer", "comemorando"], ["handsup", "mãos para cima"]]
var _pose_i := 0

func _apply_pose() -> void:
	var b = main.player.body
	if b == null or not is_instance_valid(b):
		return
	var ps: String = POSES[_pose_i][0]
	# selfie sem pose escolhida: braço esticado segurando o celular
	if ps == "":
		ps = "selfie" if main.phone_cam == 2 else ""
	b.arm_pose = ps
	b.hide_gun = true

func _drag(e: InputEvent) -> void:
	# toques de tela são tratados em _input (cada dedo separado); aqui só o mouse de verdade do PC
	if not (e is InputEventMouseMotion) or e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if _jid != -1 or _joy_zone(e.position - e.relative):
		return          # o dedo do joystick não gira a câmera
	if (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_rot(e.relative)

func _rot(rel: Vector2) -> void:
	main.cam_yaw -= rel.x * 0.006
	main.cam_pitch = clampf(main.cam_pitch - rel.y * 0.004, -1.0, 1.0)   # mesmo sentido da câmera do jogo

func _take_photo() -> void:
	if _shot_ui == null:
		return
	_shot_ui.visible = false
	_hide_joy = true          # (Lote 60) o analógico não sai na foto
	if _jui:
		_jui.visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(DIR)
	var name := "%s/foto_%d.png" % [DIR, Time.get_unix_time_from_system() * 1000.0]
	img.save_png(name)
	_hide_joy = false
	main.audio.play("shutter", null, 0.0)
	if main.collect:
		main.collect.on_photo(main.cam)
	if _shot_ui:
		_shot_ui.visible = true
		var fl := ColorRect.new()
		fl.color = Color(1, 1, 1, 0.9)
		fl.set_anchors_preset(Control.PRESET_FULL_RECT)
		fl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_shot_ui.add_child(fl)
		var tw := create_tween()
		tw.tween_property(fl, "color:a", 0.0, 0.35)
		tw.tween_callback(fl.queue_free)

# ---------------------------------------------------------------- galeria
func _photos() -> Array:
	var out := []
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".png"):
			out.append(DIR + "/" + f)
	out.sort()
	out.reverse()
	return out

func open_gallery() -> void:
	var v := _frame("Galeria")
	var ph := _photos()
	if ph.is_empty():
		_label(v, "Nenhuma foto ainda. Abra a Câmera e toque no botão branco.")
	else:
		var sc := ScrollContainer.new()
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		v.add_child(sc)
		if main.ui and main.ui.get("_scrolls") != null:
			main.ui._scrolls.append(sc)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		sc.add_child(grid)
		for path in ph.slice(0, 24):
			var img := Image.load_from_file(path)
			if img == null:
				continue
			img.resize(160, 90)
			var b := TextureButton.new()
			b.texture_normal = ImageTexture.create_from_image(img)
			b.ignore_texture_size = true
			b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
			b.custom_minimum_size = Vector2(150, 86)
			var pth: String = path
			b.pressed.connect(func(): _view_photo(pth))
			grid.add_child(b)
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_home, 52.0)

func _view_photo(path: String) -> void:
	var v := _frame("Foto")
	var img := Image.load_from_file(path)
	if img:
		var tr := TextureRect.new()
		tr.texture = ImageTexture.create_from_image(img)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(tr)
	_app_btn(v, "APAGAR", Color(0.6, 0.12, 0.12), func(): DirAccess.remove_absolute(path); open_gallery(), 52.0)
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_gallery, 52.0)

# ---------------------------------------------------------------- telefone
func open_dialer() -> void:
	var v := _frame("Telefone")
	_disp = _label(v, _num if _num != "" else "Digite o número", 34, Color(1, 1, 1))
	_disp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	for k in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]:
		var key: String = k
		var b := _app_btn(grid, key, Color(0.18, 0.18, 0.2), func(): _press(key), 62.0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var del := _app_btn(row, "APAGAR", Color(0.3, 0.3, 0.32), func(): _num = _num.substr(0, maxi(0, _num.length() - 1)); _refresh(), 58.0)
	del.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var call := _app_btn(row, "LIGAR", Color(0.12, 0.6, 0.25), _call, 58.0)
	call.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(v, "190 Polícia · 192 Ambulância", 15, Color(0.6, 0.6, 0.65))
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_home, 48.0)

func _press(k: String) -> void:
	if _num.length() < 12:
		_num += k
	main.audio.play("beep", null, -6.0)
	_refresh()

func _refresh() -> void:
	if _disp:
		_disp.text = _num if _num != "" else "Digite o número"

func _call() -> void:
	var n := _num
	_num = ""
	if n == "":
		return
	close()
	main.audio.play("ring", null, -2.0)
	await get_tree().create_timer(2.4).timeout
	match n:
		"190":
			main.call_service("police")
		"192":
			main.call_service("ambulance")
		"666":
			main.call_666()
		_:
			main.audio.play("busy", null, -2.0)

# ---------------------------------------------------------------- Uber
# ---------------------------------------------------------------- garagem: chamar um carro guardado
const KN := {"sedan": "Sedã", "hatch": "Hatch", "suv": "SUV", "pickup": "Picape", "sport": "Esportivo", "super": "Supercarro", "van": "Van", "offroad": "Jipe", "taxi": "Táxi", "police": "Viatura", "moto": "Moto", "sportbike": "Moto esportiva", "bike": "Bicicleta", "truck": "Caminhão"}
## carros por garagem: [[nome, [{node, i}]]]
func _garages() -> Array:
	var groups := {}
	var order: Array = []
	var home: Array = []
	if main.my_car and is_instance_valid(main.my_car):
		home.append({"node": main.my_car, "i": -1})
	var by_oi := {}
	for c in main.cars:
		if is_instance_valid(c) and c.has_meta("oi"):
			by_oi[int(c.get_meta("oi"))] = c
	for i in main.owned_cars.size():
		var oc: Dictionary = main.owned_cars[i]
		var gname := "Casa segura"
		if oc.has("g") and main.city.estates.has(oc.g):
			gname = main.city.estates[oc.g].name
		var ent := {"node": by_oi.get(i, null), "i": i, "kind": oc.get("kind", "sedan")}
		if gname == "Casa segura":
			home.append(ent)
		else:
			if not groups.has(gname):
				groups[gname] = []
				order.append(gname)
			groups[gname].append(ent)
	var out: Array = []
	if not home.is_empty():
		out.append(["Casa segura", home])
	for g in order:
		out.append([g, groups[g]])
	return out

func _deliver_price(c) -> int:
	var d: float = c.global_position.distance_to(main.player.global_position) if c and is_instance_valid(c) else 300.0
	return int(round((60.0 + d * 0.9) / 10.0) * 10.0)

## Lote 55: anotações com todos os códigos (o jogador digita em Pausa → CÓDIGOS)
func open_notes() -> void:
	var v := _frame("ANOTAÇÕES")
	_label(v, "Códigos: digite em Pausa → CÓDIGOS.", 16, Color(1, 0.9, 0.5))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 6)
	sc.add_child(inner)
	for c in preload("res://scripts/cheats.gd").LIST:
		var got: bool = main.cheats != null and c.id in main.cheats.unlocked
		_label(inner, ("✓ " if got else "• ") + c.name, 17, Color(0.6, 0.95, 0.6) if got else Color(0.85, 0.85, 0.9))
		_label(inner, "    \"%s\"" % c.code, 20, Color(1, 1, 1))
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_home, 52.0)

func open_garage() -> void:
	var v := _frame("GARAGEM")
	_label(v, "Escolha a garagem. O manobrista leva o carro até você.", 16)
	var gs := _garages()
	if gs.is_empty():
		_label(v, "Nenhum carro guardado ainda.", 18, Color(1, 0.8, 0.4))
	for g in gs:
		var gg: Array = g
		_app_btn(v, "%s · %d" % [gg[0], gg[1].size()], Color(0.25, 0.22, 0.18), func(): _garage_cars(gg), 58.0)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_home, 52.0)

func _garage_cars(g: Array) -> void:
	var v := _frame(g[0])
	for e in g[1]:
		var c = e.node
		var kd: String = str(c.get("variant")) if c and is_instance_valid(c) and c.get("variant") not in [null, ""] else (str(c.kind) if c and is_instance_valid(c) else str(e.get("kind", "")))
		var nm: String = KN.get(kd, kd.capitalize())
		if e.i == -1:
			nm += " (seu primeiro carro)"
		if c == null or not is_instance_valid(c) or c.get("dead"):
			_label(v, nm + " · destruído (volta ao renascer)", 16, Color(1, 0.5, 0.4))
			continue
		if c == main.player.vehicle:
			_label(v, nm + " · você está nele", 16, Color(0.6, 0.9, 0.6))
			continue
		var pr := _deliver_price(c)
		var ee: Dictionary = e
		var b := _app_btn(v, "%s · $%d" % [nm, pr], Color(0.15, 0.35, 0.6), func(): _deliver(ee, pr), 56.0)
		b.disabled = main.money < pr
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_garage, 52.0)

## o carro aparece numa rua perto (de preferência fora da vista) com o motor desligado e destrancado
func _deliver(e: Dictionary, price: int) -> void:
	var c = e.node
	if c == null or not is_instance_valid(c) or main.money < price:
		return
	var pp: Vector3 = main.player.global_position
	var best := Vector3.INF
	for k in 16:
		var a := TAU * k / 16.0
		var q: Vector3 = main.road_snap(pp + Vector3(cos(a), 0, sin(a)) * (18.0 + (k % 3) * 8.0))
		var d := Vector2(q.x - pp.x, q.z - pp.z).length()
		if d < 9.0 or d > 45.0:
			continue
		if best == Vector3.INF:
			best = q
		if main.police.hidden_from_player(q + Vector3(0, 1, 0)):
			best = q
			break
	if best == Vector3.INF:
		main._msg("Nenhuma rua por perto para entregar o carro", true)
		return
	main.money -= price
	main.audio.play("cash")
	if c.get("hold_far") != null:
		c.hold_far = false
	c.freeze = false
	var to := pp - best
	c.global_position = Vector3(best.x, main.ground_at(best + Vector3(0, 3.0, 0), [c.get_rid()], 6.0) + 0.6, best.z)
	c.rotation = Vector3(0, atan2(to.x, to.z), 0)
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO
	c.unlocked = true
	if e.i >= 0 and e.i < main.owned_cars.size():
		main.owned_cars[e.i].erase("g")       # saiu da vaga
		main.owned_cars[e.i].erase("s")
	main.used_cars.erase(c)
	main.used_cars.push_front(c)
	main.hud.banner("SEU CARRO CHEGOU", Color(0.4, 0.9, 1.0), 2.5)
	close()

func open_uber() -> void:
	var v := _frame("Uber")
	var m = main.missions
	if not m.ride.is_empty():
		_label(v, "Seu Uber está a caminho (%s)." % m.ride.name, 18)
		_app_btn(v, "CANCELAR CORRIDA", Color(0.55, 0.15, 0.15), func(): m.end_ride(false); close(), 54.0)
	elif main.player.vehicle == null:
		_label(v, "Para onde?", 20, Color(1, 1, 1))
		var sc := ScrollContainer.new()
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		v.add_child(sc)
		if main.ui and main.ui.get("_scrolls") != null:
			main.ui._scrolls.append(sc)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 8)
		sc.add_child(list)
		for d in _destinations():
			var dd: Array = d
			_app_btn(list, "%s  ·  ~$%d" % [dd[0], int(10.0 + main.player.global_position.distance_to(dd[1]) * 0.3)], Color(0.12, 0.12, 0.14), func(): m.request_ride(dd[1], dd[0]); close(), 52.0)
	if main.player.vehicle != null and m.active == "" and main.player.vehicle.get("kind") not in ["bus", "plane", "heli", "boat", "moto"] and main.player.vehicle.get("police") != true:
		_app_btn(v, "TRABALHAR DE UBER", Color(0.12, 0.5, 0.25), func(): m.start_fares("uber"); close(), 58.0)
	elif m.active == "uber":
		_label(v, "Pontos de Uber: %d  ·  valor das corridas ×%.2f" % [main.uber_pts, m._uber_mult()], 15, Color(0.6, 1.0, 0.6))
		var u: Dictionary = m.uber
		if u.is_empty():
			_label(v, "Aguardando pedidos...", 18, Color(1, 1, 1))
		else:
			var d := int(main.player.global_position.distance_to(u.pos))
			_label(v, "%s  ★%.1f  ·  %s" % [u.name, u.rating, ("a %d m" % d) if u.state == "pickup" else "a bordo"], 20, Color(1, 1, 1))
			for line in m.uber_chat.slice(-4):
				_label(v, "%s: %s" % [line[0], line[1]], 15, Color(0.75, 0.9, 1.0) if line[0] != "eu" else Color(0.85, 0.85, 0.85))
			if u.state == "pickup":
				_app_btn(v, "VER PERFIL", Color(0.15, 0.25, 0.45), func(): _uber_profile(), 48.0)
				_app_btn(v, "A CAMINHO: PODE DESCER", Color(0.12, 0.45, 0.25), func(): m.uber_msg("coming"); open_uber(), 48.0)
				var here: bool = d < 15
				var b := _app_btn(v, "CHEGUEI: PODE DESCER", Color(0.12, 0.45, 0.25), func(): m.uber_msg("here"); open_uber(), 48.0)
				b.disabled = not here
				_app_btn(v, "CANCELAR E PEGAR OUTRA", Color(0.55, 0.35, 0.1), func(): m.uber_cancel(); open_uber(), 48.0)
		_app_btn(v, "PARAR DE TRABALHAR", Color(0.55, 0.15, 0.15), func(): m._taxi_end(); close(), 52.0)
	elif main.player.vehicle == null:
		_label(v, "Para trabalhar de Uber, entre num carro.", 15, Color(0.6, 0.6, 0.65))
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_home, 48.0)

func _uber_profile() -> void:
	var v := _frame("Passageiro")
	var u: Dictionary = main.missions.uber
	if u.is_empty():
		open_uber()
		return
	_label(v, u.name, 30, Color(1, 1, 1))
	_label(v, "★ %.1f  ·  %d viagens" % [u.rating, u.rides], 20, Color(1, 0.85, 0.3))
	_label(v, "\"%s\"" % u.quote, 17, Color(0.8, 0.8, 0.85))
	_label(v, "Esperando na calçada" if u.waiting else "Ainda não desceu (mande mensagem)", 16, Color(0.6, 1.0, 0.6) if u.waiting else Color(1.0, 0.75, 0.4))
	_app_btn(v, "VOLTAR", Color(0.2, 0.2, 0.22), open_uber, 48.0)

func _destinations() -> Array:
	var c = main.city
	var out := []
	if main.hud.map_waypoint != Vector3.INF:
		out.append(["Ponto marcado no mapa", main.hud.map_waypoint])
	if not c.safehouse.is_empty():
		out.append(["Casa", c.safehouse.door])
	out.append(["Hospital", c.hospital_pos])
	out.append(["Delegacia", c.police_pos])
	for sh in c.shops:
		out.append([sh.name, sh.pos])
	out.append(["Praia", Vector3(main.world2.SHORE_X - 30.0, 0.3, 0.0)])
	out.append(["Aeroporto", Vector3(main.world2.AIR_X + 120.0, 0.3, 30.0)])
	return out
