## Shopping (Lote 46): prédio de 2 andares ao sul da rua z = −224 (x −60..−4, z −256..−306).
## Térreo: hall com 2 escadas rolantes (sobe/desce) e elevador panorâmico, 2 butiques de luxo,
## praça de alimentação e a JOALHERIA (assaltável: vitrines quebram, dinheiro alto, 4 estrelas).
## 1º andar: boliche e campinho de pênalti (leisure.gd, deslocados por OFF), quiosque e bancos.
## Estacionamento na frente e do lado leste com carros parados (main._spawn_places).
## `build(city)` é estático e não usa o sorteio da cidade (o mapa não muda); o nó cuida da escada
## rolante (degraus animados e empurrão no jogador), das luzes perto e do assalto à joalheria.
extends Node
static var prof_on := false
static var prof_us := 0

const M := preload("res://scripts/mats.gd")
const X0 := -60.0
const X1 := -4.0
const Z0 := -256.0          # fachada (norte, virada para a rua z = −224)
const Z1 := -306.0          # fundos
const FL := 0.22            # piso do térreo
const UP := 6.37            # piso do 1º andar
const ROOF := 12.8
const HALL_Z := -272.0      # frente das lojas do térreo / porta do boliche em cima
const ESC_XB := -28.0       # pé das escadas rolantes
const ESC_RUN := 10.65      # avanço horizontal (≈30°)
const ESC_Z := [-265.6, -268.4]    # sobe, desce
const ESC_HW := 0.62        # meia largura dos degraus
const ESC_SPEED := 0.55     # m/s ao longo da rampa
const ELEV := Vector3(-41.0, 0.0, -262.0)
const SHOPS := [
	# tipo, nome, x0, x1, cor
	["mall_clothes", "MAISON NOIR", -60.0, -47.0, Color(0.85, 0.7, 0.35)],
	["mall_clothes_b", "ATELIÊ AURORA", -47.0, -34.0, Color(0.95, 0.6, 0.7)],
	["mall_food", "PRAÇA DE ALIMENTAÇÃO", -34.0, -20.0, Color(1.0, 0.6, 0.2)],
	["mall_jewel", "JOALHERIA DIAMANTE", -20.0, -4.0, Color(0.6, 0.85, 1.0)]]
const VITRINES := [Vector3(-16.0, FL, -281.0), Vector3(-8.0, FL, -281.0), Vector3(-16.0, FL, -289.0), Vector3(-8.0, FL, -289.0), Vector3(-12.0, FL, -285.0)]
const JEWEL_CD := 600.0     # 10 min até a joalheria repor tudo

static var _glass: StandardMaterial3D

static func glass_mat() -> StandardMaterial3D:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.albedo_color = Color(0.6, 0.8, 0.9, 0.25)
		_glass.roughness = 0.05
		_glass.metallic = 0.4
	return _glass

static func esc_h(x: float) -> float:
	return FL + clampf((x - ESC_XB) / ESC_RUN, 0.0, 1.0) * (UP - FL)

# ================================================================== construção (estática)
static func build(c) -> Dictionary:
	var floor_m := M.plain(Color(0.88, 0.86, 0.82), 0.12)
	var ceil_m := M.plain(Color(0.93, 0.93, 0.91), 0.8)
	var wall_m := M.plain(Color(0.9, 0.88, 0.84), 0.6)
	var ext_m := M.plain(Color(0.42, 0.44, 0.5), 0.45, 0.2)
	var dark_m := M.plain(Color(0.07, 0.07, 0.08), 0.3)
	var gold_m := M.plain(Color(0.85, 0.68, 0.3), 0.25, 0.9)
	var light_m := M.emissive(Color(1.0, 0.97, 0.9), 2.2)
	var gm := glass_mat()
	var cx := (X0 + X1) * 0.5
	var cz := (Z0 + Z1) * 0.5
	var W := X1 - X0
	var D := Z0 - Z1
	# ---- pisos, laje do 1º andar (com os vãos da escada rolante e do elevador) e cobertura
	c._box(Vector3(W, 0.24, D), Vector3(cx, FL - 0.12, cz), floor_m, true)
	var holes := [Rect2(-29.0, -270.0, 11.8, 5.6), Rect2(ELEV.x - 1.45, ELEV.z - 1.45, 2.9, 2.9)]
	_slab(c, X0, X1, Z1, Z0, UP - 0.2, 0.4, holes, floor_m)
	_slab(c, X0, X1, Z1, Z0, UP - 0.42, 0.04, holes, ceil_m, false)
	# claraboia de vidro em cima do átrio da escada rolante
	_slab(c, X0, X1, Z1, Z0, ROOF, 0.3, [Rect2(-30.0, -271.0, 14.0, 7.6)], ext_m)
	c._box(Vector3(14.0, 0.06, 7.6), Vector3(-23.0, ROOF, -267.2), gm, true)
	for k in 4:
		c._box(Vector3(0.12, 0.2, 7.6), Vector3(-29.5 + k * 4.4, ROOF - 0.05, -267.2), dark_m, false)
	# ---- paredes externas
	c._box(Vector3(0.3, ROOF, D), Vector3(X0, ROOF * 0.5, cz), ext_m, true)
	c._box(Vector3(0.3, ROOF, D), Vector3(X1, ROOF * 0.5, cz), ext_m, true)
	c._box(Vector3(W + 0.3, ROOF, 0.3), Vector3(cx, ROOF * 0.5, Z1), ext_m, true)
	# fachada de vidro com porta de 8 m no meio do térreo; faixa da laje e letreiro no alto
	var dx0 := -36.0
	var dx1 := -28.0
	c._box(Vector3(dx0 - X0, UP - 0.42 - FL, 0.08), Vector3((X0 + dx0) * 0.5, (FL + UP - 0.42) * 0.5, Z0), gm, true)
	c._box(Vector3(X1 - dx1, UP - 0.42 - FL, 0.08), Vector3((dx1 + X1) * 0.5, (FL + UP - 0.42) * 0.5, Z0), gm, true)
	c._box(Vector3(dx1 - dx0, UP - 0.42 - 3.6, 0.08), Vector3((dx0 + dx1) * 0.5, (3.6 + UP - 0.42) * 0.5, Z0), gm, true)
	c._box(Vector3(dx1 - dx0 + 0.4, 0.3, 0.4), Vector3((dx0 + dx1) * 0.5, 3.6, Z0), gold_m, false)
	c._box(Vector3(W + 0.3, 0.5, 0.4), Vector3(cx, UP - 0.2, Z0), ext_m, true)
	c._box(Vector3(W, 11.3 - UP, 0.08), Vector3(cx, (UP + 11.3) * 0.5, Z0), gm, true)
	c._box(Vector3(W + 0.3, ROOF - 11.3, 0.5), Vector3(cx, (11.3 + ROOF) * 0.5, Z0), ext_m, true)
	var x := X0
	while x <= X1 + 0.01:
		if x < dx0 - 0.1 or x > dx1 + 0.1:
			c._box(Vector3(0.16, ROOF, 0.3), Vector3(x, ROOF * 0.5, Z0), dark_m, false)
		x += 4.0
	_label(c, "SHOPPING MAUÁ", Vector3(cx, 12.05, Z0 + 0.28), 0.0, Color(1.0, 0.85, 0.4), 220, 0.016)
	_label(c, "ENTRADA", Vector3((dx0 + dx1) * 0.5, 4.2, Z0 + 0.1), 0.0, Color(1, 1, 1), 70, 0.01)
	# marquise na entrada
	c._box(Vector3(12.0, 0.25, 4.0), Vector3((dx0 + dx1) * 0.5, 4.4, Z0 + 2.0), ext_m, false)
	c._box(Vector3(11.6, 0.05, 3.6), Vector3((dx0 + dx1) * 0.5, 4.26, Z0 + 2.0), light_m, false)
	# ---- frente das lojas do térreo (vitrines + porta de 3 m) e paredes entre as lojas
	var shops_out := []
	for s in SHOPS:
		var sx0: float = s[2]
		var sx1: float = s[3]
		var scx := (sx0 + sx1) * 0.5
		var col: Color = s[4]
		var hz := UP - 0.42
		c._box(Vector3(0.5, hz - FL, 0.4), Vector3(sx0 + 0.25, (FL + hz) * 0.5, HALL_Z), wall_m, true)
		c._box(Vector3(0.5, hz - FL, 0.4), Vector3(sx1 - 0.25, (FL + hz) * 0.5, HALL_Z), wall_m, true)
		var gw := (sx1 - sx0 - 1.0 - 3.0) * 0.5
		c._box(Vector3(gw, 3.0, 0.06), Vector3(sx0 + 0.5 + gw * 0.5, FL + 1.5, HALL_Z), gm, true)
		c._box(Vector3(gw, 3.0, 0.06), Vector3(sx1 - 0.5 - gw * 0.5, FL + 1.5, HALL_Z), gm, true)
		c._box(Vector3(sx1 - sx0 - 1.0, hz - FL - 3.0, 0.4), Vector3(scx, (FL + 3.0 + hz) * 0.5, HALL_Z), dark_m, true)
		c._box(Vector3(sx1 - sx0 - 1.2, 0.08, 0.1), Vector3(scx, FL + 3.05, HALL_Z + 0.22), gold_m, false)
		_label(c, s[1], Vector3(scx, 4.4, HALL_Z + 0.22), 0.0, col, 110, 0.009)
		if sx1 < X1 - 0.1:
			c._box(Vector3(0.25, hz - FL, HALL_Z - Z1), Vector3(sx1, (FL + hz) * 0.5, (HALL_Z + Z1) * 0.5), wall_m, true)
		# luzes do teto da loja
		for k in 3:
			c._box(Vector3(sx1 - sx0 - 4.0, 0.04, 0.5), Vector3(scx, hz - 0.03, -278.0 - k * 9.0), light_m, false)
	shops_out.append(_boutique(c, SHOPS[0], Color(0.06, 0.06, 0.07), gold_m, 0))
	shops_out.append(_boutique(c, SHOPS[1], Color(0.95, 0.93, 0.92), M.plain(Color(0.85, 0.55, 0.5), 0.3, 0.7), 1))
	shops_out.append(_food(c, SHOPS[2]))
	shops_out.append(_jewel(c, SHOPS[3], gold_m))
	for sh in shops_out:
		c.shops.append(sh)
	# ---- hall: luzes, bancos, vasos, mesas da praça de alimentação
	for k in 6:
		# Lote 47: a luminária do teto do térreo que caía no vão das escadas rolantes ficava "solta"
		# atravessando a escada: ela vai para a beira do vão
		var lx := -58.0 + k * 9.0
		if lx > ESC_XB - 1.5 and lx < ESC_XB + ESC_RUN + 1.5:
			c._box(Vector3(0.6, 0.04, 4.0), Vector3(lx, UP - 0.45, -261.0), light_m, false)
			continue
		c._box(Vector3(0.6, 0.04, 10.0), Vector3(lx, UP - 0.45, -264.0), light_m, false)
	for t in [Vector3(-56.0, FL, -260.0), Vector3(-51.0, FL, -260.0), Vector3(-56.0, FL, -266.5), Vector3(-51.0, FL, -266.5)]:
		c._table(t, Vector2(1.2, 1.2), Color(0.95, 0.95, 0.95))
		for a in 4:
			var ang := a * PI * 0.5
			c._chair(t + Vector3(sin(ang), 0, cos(ang)) * 1.0, ang + PI, Color(0.85, 0.35, 0.15))
	for p in [Vector3(-46.5, FL, -258.0), Vector3(-35.5, FL, -258.0), Vector3(-12.0, FL, -258.0), Vector3(-6.0, FL, -270.0)]:
		c._plant(p)
	for b in [Vector3(-12.0, FL, -262.0), Vector3(-8.0, FL, -262.0)]:
		c._box(Vector3(2.4, 0.45, 0.6), b + Vector3(0, 0.22, 0), M.plain(Color(0.35, 0.22, 0.12), 0.5), true)
	# ---- escadas rolantes (rampa lisa de colisão + estrutura; degraus animados no nó)
	var ang := atan2(UP - FL, ESC_RUN)
	var L := Vector2(ESC_RUN, UP - FL).length()
	var mid := Vector3(ESC_XB + ESC_RUN * 0.5, (FL + UP) * 0.5, 0)
	var bs := Basis(Vector3(0, 0, 1), ang)
	for i in 2:
		var ez: float = ESC_Z[i]
		var up_n: Vector3 = bs * Vector3.UP
		# estrutura (treliça) por baixo da rampa
		c._boxr(Vector3(L, 0.9, 1.5), Transform3D(bs, Vector3(mid.x, mid.y, ez) - up_n * 0.47), M.plain(Color(0.55, 0.57, 0.6), 0.35, 0.6), false)
		c._col_box(Vector3(L, 0.1, 1.3), Transform3D(bs, Vector3(mid.x, mid.y, ez) - up_n * 0.05))
		for sd in [-1.0, 1.0]:
			# corrimão de vidro com colisão, faixa preta em cima
			var bz: float = ez + sd * 0.72
			c._boxr(Vector3(L + 0.6, 0.95, 0.05), Transform3D(bs, Vector3(mid.x, mid.y, bz) + up_n * 0.5), gm, false)
			c._col_box(Vector3(L + 0.6, 1.0, 0.1), Transform3D(bs, Vector3(mid.x, mid.y, bz) + up_n * 0.5))
			c._boxr(Vector3(L + 0.8, 0.07, 0.12), Transform3D(bs, Vector3(mid.x, mid.y, bz) + up_n * 1.0), dark_m, false)
		# chapas de pente nas pontas
		c._box(Vector3(1.0, 0.02, 1.3), Vector3(ESC_XB - 0.55, FL + 0.01, ez), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.8), false)
		c._box(Vector3(1.0, 0.02, 1.3), Vector3(ESC_XB + ESC_RUN + 0.55, UP + 0.01, ez), M.plain(Color(0.7, 0.7, 0.72), 0.3, 0.8), false)
	# guarda-corpo do vão no 1º andar (a ponta de cima, onde a escada chega, fica aberta)
	var rail_h := 1.05
	for z in [-264.4, -270.0]:
		c._box(Vector3(11.8, rail_h, 0.06), Vector3(-23.1, UP + rail_h * 0.5, z), gm, true)
		c._box(Vector3(11.8, 0.06, 0.1), Vector3(-23.1, UP + rail_h, z), gold_m, false)
	c._box(Vector3(0.06, rail_h, 5.6), Vector3(-29.0, UP + rail_h * 0.5, -267.2), gm, true)
	c._box(Vector3(0.06, rail_h, 1.1), Vector3(-17.25, UP + rail_h * 0.5, -267.0), gm, true)
	# ---- poço do elevador panorâmico (vidro nos 3 lados; portas e cabine são do places.gd)
	var et := UP + 2.8
	for sd in [-1.0, 1.0]:
		c._box(Vector3(0.06, et - FL, 2.9), Vector3(ELEV.x + sd * 1.45, (FL + et) * 0.5, ELEV.z), gm, true)
		# laterais da face das portas (+z) e vidro entre os andares
		c._box(Vector3(0.7, et - FL, 0.06), Vector3(ELEV.x + sd * 1.1, (FL + et) * 0.5, ELEV.z + 1.45), gm, true)
		c._box(Vector3(0.1, et - FL, 0.1), Vector3(ELEV.x + sd * 1.45, (FL + et) * 0.5, ELEV.z + 1.45), dark_m, false)
		c._box(Vector3(0.1, et - FL, 0.1), Vector3(ELEV.x + sd * 1.45, (FL + et) * 0.5, ELEV.z - 1.45), dark_m, false)
	c._box(Vector3(2.9, et - FL, 0.06), Vector3(ELEV.x, (FL + et) * 0.5, ELEV.z - 1.45), gm, true)
	c._box(Vector3(1.5, UP - FL - 2.5, 0.06), Vector3(ELEV.x, (FL + 2.5 + UP) * 0.5, ELEV.z + 1.45), gm, true)
	c._box(Vector3(1.5, et - UP - 2.5, 0.06), Vector3(ELEV.x, (UP + 2.5 + et) * 0.5, ELEV.z + 1.45), gm, true)
	c._box(Vector3(3.1, 0.3, 3.1), Vector3(ELEV.x, et + 0.15, ELEV.z), dark_m, true)
	_label(c, "ELEVADOR", Vector3(ELEV.x, FL + 2.75, ELEV.z + 1.5), 0.0, Color(1, 1, 1), 40, 0.007)
	# ---- 1º andar: quiosque de sorvete, bancos, vasos, placas
	c._box(Vector3(3.0, 1.1, 1.6), Vector3(-54.0, UP + 0.55, -262.0), M.plain(Color(0.95, 0.5, 0.7), 0.4), true)
	c._box(Vector3(3.2, 0.12, 1.8), Vector3(-54.0, UP + 2.6, -262.0), M.plain(Color(0.95, 0.95, 0.95), 0.4), false)
	for sd in [-1.0, 1.0]:
		c._box(Vector3(0.08, 1.5, 0.08), Vector3(-54.0 + sd * 1.45, UP + 1.85, -261.3), gold_m, false)
	_label(c, "SORVETES", Vector3(-54.0, UP + 2.9, -261.0), 0.0, Color(1.0, 0.6, 0.8), 60, 0.009)
	for b in [Vector3(-48.0, UP, -259.0), Vector3(-34.0, UP, -259.0), Vector3(-12.0, UP, -259.0)]:
		c._box(Vector3(2.4, 0.45, 0.6), b + Vector3(0, 0.22, 0), M.plain(Color(0.35, 0.22, 0.12), 0.5), true)
	for p in [Vector3(-58.0, UP, -270.0), Vector3(-33.0, UP, -270.5), Vector3(-6.0, UP, -258.0), Vector3(-6.0, UP, -270.5)]:
		c._plant(p)
	for k in 6:
		c._box(Vector3(0.6, 0.04, 10.0), Vector3(-58.0 + k * 9.0, ROOF - 0.17, -264.0), light_m, false)
	_label(c, "BOLICHE ▶", Vector3(-46.0, UP + 3.4, -270.9), 0.0, Color(1.0, 0.4, 0.85), 60, 0.009)
	_label(c, "◀ PÊNALTI", Vector3(-20.0, UP + 3.4, -273.5), 0.0, Color(1.0, 0.95, 0.3), 60, 0.009)
	# ---- estacionamento: na frente (2 fileiras) e no lado leste
	var asph := M.asphalt()
	var white := M.plain(Color(0.95, 0.95, 0.95), 0.6)
	c._box(Vector3(70.0, 0.06, 22.0), Vector3(-26.0, 0.03, -244.0), asph, false)
	c._box(Vector3(12.0, 0.06, 52.0), Vector3(2.0, 0.03, -281.0), asph, false)
	var spots := []
	var xx := -58.6
	while xx < 7.0:
		for row in [-238.0, -250.5]:
			c._box(Vector3(0.12, 0.01, 5.0), Vector3(xx, 0.065, row), white, false)
		if xx + 2.8 < 7.0:
			if absf(xx + 1.4 - (dx0 + dx1) * 0.5) > 6.0:
				spots.append([Vector3(xx + 1.4, 0.8, -250.5), PI])
			spots.append([Vector3(xx + 1.4, 0.8, -238.0), 0.0])
		xx += 2.8
	var zz := -258.0
	while zz > -305.0:
		c._box(Vector3(5.0, 0.01, 0.12), Vector3(4.5, 0.065, zz), white, false)
		if zz - 2.8 > -305.0:
			spots.append([Vector3(4.5, 0.8, zz - 1.4), PI * 0.5])
		zz -= 2.8
	_label(c, "ESTACIONAMENTO", Vector3(-58.0, 3.0, -234.0), 0.0, Color(0.4, 0.75, 1.0), 60, 0.01)
	c._box(Vector3(0.15, 3.2, 0.15), Vector3(-58.0, 1.6, -234.2), dark_m, true)
	# vagas escolhidas sem sorteio (as mesmas toda vez): ~1 em 3 ocupadas
	var cars := []
	for i in spots.size():
		if (i * 7 + 3) % 3 == 0:
			cars.append(spots[i])
	# gente parada: olhando vitrine, comendo, no 1º andar
	var people := [[Vector3(-55.0, FL, -274.5), PI], [Vector3(-42.0, FL, -274.0), PI], [Vector3(-30.0, FL, -290.0), 0.3],
		[Vector3(-25.0, FL, -291.0), -0.4], [Vector3(-56.0, FL, -261.2), 0.0], [Vector3(-51.0, FL, -265.3), PI],
		[Vector3(-52.0, FL, -285.0), PI * 0.5], [Vector3(-40.0, FL, -288.0), -PI * 0.5], [Vector3(-48.0, UP, -263.0), PI * 0.3],
		[Vector3(-52.0, UP, -260.5), PI], [Vector3(-10.0, UP, -264.0), -PI * 0.5], [Vector3(-14.0, FL, -276.0), PI]]
	c.map_houses.append(PackedVector2Array([Vector2(X0, Z0), Vector2(X1, Z0), Vector2(X1, Z1), Vector2(X0, Z1)]))
	# percurso de pedestres no hall do térreo
	c.walk_loops.append([Vector3(-58.0, FL, -258.5), Vector3(-44.5, FL, -258.5), Vector3(-44.5, FL, -270.5), Vector3(-58.0, FL, -270.5)])
	return {"entry": Vector3((dx0 + dx1) * 0.5, 0.3, Z0 + 2.5), "cars": cars, "people": people, "rect": Rect2(X0, Z1, W, D),
		"elev": Transform3D(Basis(), ELEV), "jewel": shops_out[3]}

static func _label(c, t: String, p: Vector3, yaw: float, col: Color, size := 64, px := 0.01) -> void:
	var l := Label3D.new()
	l.text = t
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 10
	l.shaded = false
	l.double_sided = false
	l.rotation.y = yaw
	l.position = p
	c.add_child(l)

## laje com vãos: divide o retângulo pelas bordas dos vãos e põe uma caixa em cada pedaço cheio
static func _slab(c, x0: float, x1: float, z0: float, z1: float, y: float, t: float, holes: Array, mat: Material, col := true) -> void:
	var xs := [x0, x1]
	var zs := [z0, z1]
	for h in holes:
		xs.append_array([h.position.x, h.end.x])
		zs.append_array([h.position.y, h.end.y])
	xs.sort()
	zs.sort()
	for i in xs.size() - 1:
		for j in zs.size() - 1:
			var a: float = xs[i]
			var b: float = xs[i + 1]
			var e: float = zs[j]
			var f: float = zs[j + 1]
			if b - a < 0.01 or f - e < 0.01:
				continue
			var ctr := Vector2((a + b) * 0.5, (e + f) * 0.5)
			var inside := false
			for h in holes:
				if h.has_point(ctr):
					inside = true
			if not inside:
				c._box(Vector3(b - a, t, f - e), Vector3(ctr.x, y, ctr.y), mat, col)

## butique: araras com roupas, manequins na vitrine, espelhos, pufe, balcão no fundo
static func _boutique(c, s: Array, floor_c: Color, trim: Material, style: int) -> Dictionary:
	var x0: float = s[2]
	var x1: float = s[3]
	var cx := (x0 + x1) * 0.5
	c._box(Vector3(x1 - x0 - 0.3, 0.02, HALL_Z - Z1 - 0.3), Vector3(cx, FL + 0.01, (HALL_Z + Z1) * 0.5), M.plain(floor_c, 0.1), false)
	var rack_m := M.plain(Color(0.2, 0.2, 0.22), 0.3, 0.8)
	for r in 3:
		var rz := -279.0 - r * 6.0
		for sd in [-1.0, 1.0]:
			var rx: float = cx + sd * 3.2
			c._box(Vector3(0.05, 1.6, 0.05), Vector3(rx, FL + 0.8, rz - 1.4), rack_m, false)
			c._box(Vector3(0.05, 1.6, 0.05), Vector3(rx, FL + 0.8, rz + 1.4), rack_m, false)
			c._box(Vector3(0.05, 0.05, 2.9), Vector3(rx, FL + 1.58, rz), trim, false)
			c._col_box(Vector3(0.6, 1.6, 2.8), Transform3D(Basis(), Vector3(rx, FL + 0.8, rz)))
			for k in 7:
				var hue := fmod(0.07 * k + 0.31 * r + (0.5 if style == 1 else 0.0) + (0.13 if sd > 0 else 0.0), 1.0)
				var cc := Color.from_hsv(hue, 0.25 if style == 1 else 0.55, 0.85 if style == 1 else 0.45)
				c._box(Vector3(0.5, 0.85, 0.06), Vector3(rx, FL + 1.12, rz - 1.2 + k * 0.4), M.plain(cc, 0.9), false)
	# manequins na vitrine
	for k in 2:
		var mp := Vector3(cx + (k * 2 - 1) * 3.0, FL, HALL_Z - 1.0)
		var bm := M.plain(Color(0.92, 0.92, 0.92) if style == 1 else Color(0.15, 0.15, 0.16), 0.3)
		c._box(Vector3(0.5, 0.06, 0.5), mp + Vector3(0, 0.03, 0), trim, false)
		c._box(Vector3(0.05, 0.9, 0.05), mp + Vector3(0, 0.5, 0), trim, false)
		c._box(Vector3(0.42, 0.7, 0.24), mp + Vector3(0, 1.3, 0), M.plain(Color.from_hsv(0.12 * k + (0.6 if style == 0 else 0.95), 0.6, 0.55), 0.8), true)
		c._box(Vector3(0.2, 0.26, 0.22), mp + Vector3(0, 1.82, 0), bm, false)
	# espelhos e pufe
	c._box(Vector3(0.06, 2.2, 1.4), Vector3(x0 + 0.35, FL + 1.3, -296.0), M.plain(Color(0.85, 0.9, 0.95), 0.02, 1.0), false)
	c._box(Vector3(1.2, 0.45, 1.2), Vector3(cx, FL + 0.23, -293.0), M.plain(Color(0.75, 0.1, 0.2) if style == 0 else Color(0.9, 0.75, 0.8), 0.8), true)
	# balcão
	var counter := Vector3(cx, 0.3, -300.0)
	c._box(Vector3(3.2, 1.05, 0.7), Vector3(cx, FL + 0.52, -300.0), M.plain(floor_c.lerp(Color(0.5, 0.5, 0.5), 0.3), 0.2), true)
	c._box(Vector3(3.3, 0.06, 0.8), Vector3(cx, FL + 1.06, -300.0), trim, false)
	return {"type": s[0], "pos": Vector3(cx, 0.3, HALL_Z), "counter": counter, "clerk": Vector3(cx, 0.3, -301.6), "center": Vector3(cx, 0.3, -289.0),
		"name": s[1], "col": s[4], "box": Rect2(x0, Z1, x1 - x0, HALL_Z - Z1), "safe": Vector3.INF, "mall": true}

## praça de alimentação: 3 quiosques com painel de cardápio aceso e mesas
static func _food(c, s: Array) -> Dictionary:
	var x0: float = s[2]
	var x1: float = s[3]
	var cx := (x0 + x1) * 0.5
	var names := [["PASTEL & CIA", Color(1.0, 0.75, 0.2)], ["BURGER PREMIUM", Color(0.95, 0.3, 0.2)], ["SUSHI MAUÁ", Color(0.3, 0.8, 0.6)]]
	for k in 3:
		var kx := x0 + 2.4 + k * 4.6
		c._box(Vector3(3.8, 1.05, 0.8), Vector3(kx, FL + 0.52, -299.0), M.plain(names[k][1].darkened(0.3), 0.4), true)
		c._box(Vector3(3.9, 0.06, 0.9), Vector3(kx, FL + 1.06, -299.0), M.plain(Color(0.92, 0.92, 0.9), 0.2), false)
		c._box(Vector3(3.6, 1.0, 0.08), Vector3(kx, FL + 3.2, -305.6), M.emissive(names[k][1], 1.3), false)
		_label(c, names[k][0], Vector3(kx, FL + 3.2, -305.5), 0.0, Color(1, 1, 1), 50, 0.008)
		c._box(Vector3(3.8, 2.2, 0.3), Vector3(kx, FL + 1.1, -305.3), M.plain(Color(0.6, 0.6, 0.62), 0.3, 0.7), false)
	for t in [Vector3(-31.0, FL, -278.0), Vector3(-25.0, FL, -278.0), Vector3(-31.0, FL, -284.5), Vector3(-25.0, FL, -284.5), Vector3(-28.0, FL, -291.0)]:
		c._table(t, Vector2(1.1, 1.1), Color(0.95, 0.95, 0.93))
		for a in 4:
			var ang := a * PI * 0.5 + PI * 0.25
			c._chair(t + Vector3(sin(ang), 0, cos(ang)) * 0.95, ang + PI, Color(0.95, 0.55, 0.15))
	var counter := Vector3(x0 + 7.0, 0.3, -299.0)
	return {"type": s[0], "pos": Vector3(cx, 0.3, HALL_Z), "counter": counter, "clerk": Vector3(x0 + 7.0, 0.3, -300.6), "center": Vector3(cx, 0.3, -289.0),
		"name": s[1], "col": s[4], "box": Rect2(x0, Z1, x1 - x0, HALL_Z - Z1), "safe": Vector3.INF, "mall": true}

## joalheria: piso escuro, frisos dourados, base das vitrines (o vidro e as joias são do nó, quebram),
## balcão com a atendente, cofre no fundo e câmeras de segurança
static func _jewel(c, s: Array, gold_m: Material) -> Dictionary:
	var x0: float = s[2]
	var x1: float = s[3]
	var cx := (x0 + x1) * 0.5
	c._box(Vector3(x1 - x0 - 0.3, 0.02, HALL_Z - Z1 - 0.3), Vector3(cx, FL + 0.01, (HALL_Z + Z1) * 0.5), M.plain(Color(0.08, 0.08, 0.12), 0.08, 0.3), false)
	for z in [-275.0, -295.0]:
		c._box(Vector3(x1 - x0 - 0.6, 0.05, 0.05), Vector3(cx, FL + 3.0, z), gold_m, false)
	var base_m := M.plain(Color(0.12, 0.1, 0.14), 0.3)
	for v in VITRINES:
		c._box(Vector3(1.6, 0.95, 0.9), v + Vector3(0, 0.48, 0), base_m, true)
		c._box(Vector3(1.66, 0.05, 0.96), v + Vector3(0, 0.97, 0), gold_m, false)
		c._col_box(Vector3(1.6, 0.55, 0.9), Transform3D(Basis(), v + Vector3(0, 1.25, 0)))
	var counter := Vector3(cx, 0.3, -299.0)
	c._box(Vector3(4.0, 1.05, 0.7), Vector3(cx, FL + 0.52, -299.0), base_m, true)
	c._box(Vector3(4.1, 0.06, 0.8), Vector3(cx, FL + 1.06, -299.0), gold_m, false)
	# cofre e câmeras
	c._box(Vector3(1.6, 2.0, 0.9), Vector3(cx + 5.0, FL + 1.0, -305.2), M.plain(Color(0.35, 0.37, 0.4), 0.3, 0.9), true)
	c._box(Vector3(0.5, 0.5, 0.06), Vector3(cx + 5.0, FL + 1.1, -304.72), gold_m, false)
	for p in [Vector3(x0 + 0.5, 4.8, -273.0), Vector3(x1 - 0.5, 4.8, -304.5)]:
		c._box(Vector3(0.25, 0.2, 0.4), p, M.plain(Color(0.9, 0.9, 0.9), 0.4), false)
	_label(c, "◆", Vector3(cx, 4.4, HALL_Z + 0.24) + Vector3(-5.4, 0, 0), 0.0, Color(0.6, 0.9, 1.0), 140, 0.01)
	return {"type": s[0], "pos": Vector3(cx, 0.3, HALL_Z), "counter": counter, "clerk": Vector3(cx, 0.3, -300.6), "center": Vector3(cx, 0.3, -289.0),
		"name": s[1], "col": s[4], "box": Rect2(x0, Z1, x1 - x0, HALL_Z - Z1), "safe": Vector3.INF, "mall": true}

# ================================================================== runtime
var main
var _steps: MultiMeshInstance3D
var _t := 0.0
var _near := false
var _lights: Array = []
var vits: Array = []         # [{pos, glass, gems: [MeshInstance3D], broken, taken}]
var rob := {}                # assalto em andamento: {t, left}
var _rob_cd := 0.0
var _gem_mats: Array = []

func setup(m) -> void:
	main = m
	if main.city.get("mall") == null or main.city.mall.is_empty():
		return
	main.places.add_elevator(main.city.mall.elev, FL, UP, true)
	# degraus: 1 MultiMesh para as duas escadas
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3(0.4, 0.24, ESC_HW * 2.0)
	mm.mesh = bm
	mm.instance_count = 2 * _nsteps()
	_steps = MultiMeshInstance3D.new()
	_steps.multimesh = mm
	_steps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_steps.material_override = M.plain(Color(0.25, 0.26, 0.28), 0.4, 0.7)
	add_child(_steps)
	_update_steps()
	for lp in [Vector3(-50.0, 5.0, -264.0), Vector3(-22.0, 5.0, -264.0), Vector3(-12.0, 5.0, -287.0), Vector3(-40.0, 5.0, -287.0), Vector3(-30.0, 11.5, -264.0), Vector3(-52.0, 11.5, -264.0), Vector3(-10.0, 11.5, -264.0)]:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.96, 0.88)
		l.light_energy = 1.1
		l.omni_range = 16.0
		l.shadow_enabled = false
		l.position = lp
		l.visible = false
		l.set_meta("want", false)
		l.add_to_group("lim_light")
		add_child(l)
		_lights.append(l)
	_build_vitrines()

func _nsteps() -> int:
	return int((ESC_RUN + 1.6) / 0.42) + 1

func _build_vitrines() -> void:
	var gm := glass_mat()
	if _gem_mats.is_empty():
		for col in [Color(0.6, 0.9, 1.0), Color(1.0, 0.85, 0.3), Color(0.9, 0.2, 0.3), Color(0.3, 0.95, 0.5)]:
			_gem_mats.append(M.emissive(col, 1.6))
	for v in vits:
		if is_instance_valid(v.glass):
			v.glass.queue_free()
		for g in v.gems:
			if is_instance_valid(g):
				g.queue_free()
	vits.clear()
	for i in VITRINES.size():
		var p: Vector3 = VITRINES[i]
		var g := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(1.6, 0.55, 0.9)
		g.mesh = b
		g.material_override = gm
		g.position = p + Vector3(0, 1.25, 0)
		g.visibility_range_end = 120.0     # (Lote 57) não desenha de longe (menos de 2 px)
		add_child(g)
		var gems := []
		for k in 6:
			var gi := MeshInstance3D.new()
			var gb := BoxMesh.new()
			gb.size = Vector3(0.12, 0.08, 0.12) if k % 2 == 0 else Vector3(0.18, 0.04, 0.1)
			gi.mesh = gb
			gi.material_override = _gem_mats[(i + k) % _gem_mats.size()]
			gi.position = p + Vector3(-0.6 + (k % 3) * 0.6, 1.04, -0.2 + (k / 3) * 0.4)
			gi.rotation.y = k * 0.7
			gi.visibility_range_end = 35.0     # (Lote 57) joia de 4–18 cm: some só quando vira <2 px
			add_child(gi)
			gems.append(gi)
		vits.append({"pos": p + Vector3(0, 0.3, 0), "glass": g, "gems": gems, "broken": false, "taken": false})

func reset() -> void:
	rob = {}
	_rob_cd = 0.0
	_build_vitrines()

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(dt: float) -> void:
	if not prof_on:
		_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(dt: float) -> void:
	if main == null or _steps == null:
		return
	var pp: Vector3 = main.cam.global_position
	var near: bool = Vector2(pp.x - (X0 + X1) * 0.5, pp.z - (Z0 + Z1) * 0.5).length() < 75.0
	if near != _near:
		_near = near
		_steps.visible = near
		for l in _lights:
			l.set_meta("want", near)   # o limitador de luzes (daynight) decide quais acendem
	if near:
		_t += dt
		_update_steps()

func _update_steps() -> void:
	var mm := _steps.multimesh
	var n := _nsteps()
	var off := fmod(_t * ESC_SPEED * cos(atan2(UP - FL, ESC_RUN)), 0.42)
	for i in 2:
		for k in n:
			var s: float = (off if i == 0 else 0.42 - off) + k * 0.42 - 0.8
			var x := ESC_XB + s
			var xf := Transform3D(Basis(), Vector3(x, esc_h(x) - 0.1, ESC_Z[i]))
			if s < -0.8 or s > ESC_RUN + 0.8:
				xf = xf.scaled_local(Vector3.ZERO)
			mm.set_instance_transform(i * n + k, xf)

## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _physics_process(dt: float) -> void:
	if not prof_on:
		_physics_process_body(dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_physics_process_body(dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _physics_process_body(dt: float) -> void:
	if main == null or _steps == null:
		return
	if _rob_cd > 0.0:
		_rob_cd -= dt
		if _rob_cd <= 0.0 and rob.is_empty():
			_build_vitrines()
	if not rob.is_empty():
		rob.t -= dt
		if rob.t <= 0.0 or main.combat.dead:
			rob = {}
	# escada rolante: leva o jogador a pé que está em cima dos degraus
	var pl = main.player
	if pl.vehicle != null or main.combat.dead or not _near:
		return
	var p: Vector3 = pl.global_position
	for i in 2:
		if absf(p.z - ESC_Z[i]) > ESC_HW + 0.1 or p.x < ESC_XB - 0.5 or p.x > ESC_XB + ESC_RUN + 0.5:
			continue
		if absf(p.y - esc_h(p.x)) > 0.7:
			continue
		var a := atan2(UP - FL, ESC_RUN)
		var sg := 1.0 if i == 0 else -1.0
		var mv := Vector3(cos(a) * sg, sin(a) * sg, 0) * ESC_SPEED * dt
		if (i == 0 and p.x > ESC_XB + ESC_RUN) or (i == 1 and p.x < ESC_XB):
			mv.y = 0.0
		if mv.y > 0.0:
			mv.y += 0.01
		pl.global_position += mv
		# centraliza no degrau devagar
		pl.global_position.z = lerpf(pl.global_position.z, ESC_Z[i], minf(1.0, dt * 2.0))
		break

# ---------------------------------------------------------------- joalheria
func _jewel_shop() -> Dictionary:
	return main.city.mall.get("jewel", {})

func action_at(p: Vector3) -> String:
	if main == null or _steps == null or not _near:
		return ""
	var js := _jewel_shop()
	if js.is_empty():
		return ""
	if not rob.is_empty():
		for v in vits:
			if not v.taken and Vector2(p.x - v.pos.x, p.z - v.pos.z).length() < 1.5 and absf(p.y - v.pos.y) < 1.5:
				return "jewel_grab"
		return ""
	var cp: Vector3 = js.counter + (js.counter - js.clerk).normalized() * 1.3
	if Vector2(cp.x - p.x, cp.z - p.z).length() < 1.9 and absf(p.y - cp.y) < 1.5:
		if main.combat.weapon in ["fist", "grenade", "molotov"]:
			return "jewel_look"
		return "jewel_rob"
	return ""

func label(act: String) -> String:
	return {"jewel_rob": "ASSALTAR", "jewel_grab": "PEGAR JOIAS", "jewel_look": "VER JOIAS"}.get(act, "")

func hint(act: String) -> String:
	match act:
		"jewel_rob":
			if _rob_cd > 0.0:
				return "Joalheria · vitrines vazias, volte mais tarde"
			return "Joalheria Diamante · ASSALTE: quebre as vitrines e pegue as joias (4 estrelas!)"
		"jewel_grab": return "Quebre a vitrine e pegue as joias · fuja antes da polícia chegar"
		"jewel_look": return "Joalheria Diamante · só olhando (com uma arma dá para assaltar)"
	return ""

func do_action(act: String) -> void:
	match act:
		"jewel_rob": _start_rob()
		"jewel_grab": _grab()
		"jewel_look": main._msg("Joias lindas... e caríssimas", true)

func _start_rob() -> void:
	if _rob_cd > 0.0:
		main._msg("As vitrines estão vazias. Volte mais tarde", true)
		return
	var q = main.clerks.get("mall_jewel")
	if q != null and is_instance_valid(q) and not q.down:
		q.mode = "handsup"
		q.mode_t = 30.0
		q.body.arm_pose = "handsup"
	rob = {"t": 90.0}
	_rob_cd = JEWEL_CD
	main.audio.play("horn", _jewel_shop().center, 4.0)
	main.hud.banner("ASSALTO À JOALHERIA!", Color(1.0, 0.85, 0.3))
	main.hud.alert("ALARME DA JOALHERIA: a polícia está a caminho  ★★★★", Color(1, 0.8, 0.2), 4.0)
	_raise_four()

func _raise_four() -> void:
	if main.ai_ignore:
		return
	if main.wanted < 4:
		main.wanted = 4
	main.heat = maxf(main.heat, main.HEAT[4])
	main.police.on_crime()
	main.police.knows = true
	main.police.last_known = main.player.global_position

func _grab() -> void:
	var p: Vector3 = main.player.global_position
	for v in vits:
		if v.taken or Vector2(p.x - v.pos.x, p.z - v.pos.z).length() > 1.6:
			continue
		v.taken = true
		v.broken = true
		if is_instance_valid(v.glass):
			v.glass.visible = false
		for g in v.gems:
			if is_instance_valid(g):
				g.visible = false
		main.audio.play("glass", v.pos, 2.0)
		main.player.body.punch_t = 0.3
		var cash: int = main.rng.randi_range(1400, 2600)
		main._give_cash(cash)
		_raise_four()
		var left := vits.filter(func(x): return not x.taken).size()
		if left == 0:
			main.hud.banner("JOALHERIA LIMPA! FUJA!", Color(1.0, 0.85, 0.3))
			rob = {}
		return
