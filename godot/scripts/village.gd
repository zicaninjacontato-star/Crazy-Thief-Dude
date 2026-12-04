extends RefCounted
## Lote 34 — VILA DO FAROL (ilha do sul): o lado pobre da cidade.
## Barracos de tijolo e madeira com telhado de zinco, ruas de terra em anel em volta da rua principal,
## comércio pequeno (brechó, armas, mercadinho, bar, oficina), Posto de Saúde e Posto Policial
## (polícia e médicos "do interior"), campinho de terra, pracinha, o morro pequeno e o farol detalhado
## com escada em caracol por fora até a galeria lá em cima.
## Sorteio próprio (semente fixa): não mexe no sorteio da cidade (o mapa do resto continua igual).

const M := preload("res://scripts/mats.gd")
const W2 := preload("res://scripts/world2.gd")

# rua principal (x = MAIN_X) e anel de terra (retângulo RING)
const MAIN_X := 210.0
const RING := Rect2(120.0, -640.0, 160.0, 80.0)      # x 120..280, z −640..−560 (a leste fica a praia)
const HILL := Vector2(85.0, -708.0)
const LH_H := 24.0                                    # altura da galeria do farol

var c                     # city.gd
var r := RandomNumberGenerator.new()
var info := {}

static func lighthouse_pos() -> Vector3:
	# a leste de SHORE_X é praia (desce para o mar): o farol fica na ponta sul, ainda em terra firme
	return Vector3(W2.SHORE_X - 30.0, 0.0, W2.ISLAND.position.y + 20.0)

## cor de carro velho: desbotada, puxando para o bege/cinza
static func old_color(rng: RandomNumberGenerator) -> Color:
	var cols := [Color(0.62, 0.56, 0.45), Color(0.45, 0.5, 0.55), Color(0.55, 0.25, 0.2), Color(0.3, 0.42, 0.35), Color(0.72, 0.7, 0.66),
		Color(0.4, 0.36, 0.5), Color(0.66, 0.55, 0.3), Color(0.25, 0.3, 0.42)]
	return (cols[rng.randi() % cols.size()] as Color).lerp(Color(0.6, 0.58, 0.55), rng.randf_range(0.0, 0.3))

## carro velho: amassadinhos e (às vezes) para-brisa trincado; motor mais fraco
static func make_old(c, rng: RandomNumberGenerator) -> void:
	if c == null or not c.has_method("bump_dent"):
		return
	c.set_meta("old", true)
	var hz: float = c.body_size.z * 0.5
	for k in rng.randi_range(1, 3):
		var lp := Vector3(rng.randf_range(-1.2, 1.2), 0.5, rng.randf_range(-hz, hz) * 1.3)
		c.bump_dent(c.global_transform * lp, rng.randf_range(9.0, 13.0))
	if c.get("eng_mult") != null:
		c.eng_mult = 0.7

## carros velhos estacionados na beira das ruas de terra (pontos fixos)
static func parked_spots() -> Array:
	# fora das faixas do anel (lá os carros parados atrapalhavam o trânsito e tombavam nas cercas):
	# canto da pracinha e do campinho
	return [[Vector3(240, 0, -586), 0.0], [Vector3(266, 0, -592), PI], [Vector3(146, 0, -583), PI * 0.5], [Vector3(180, 0, -617), -PI * 0.5]]

static func in_village(p: Vector3) -> bool:
	return W2.ISLAND.grow(6.0).has_point(Vector2(p.x, p.z))

func build(city) -> Dictionary:
	c = city
	r.seed = 3434
	var x0: float = RING.position.x
	var x1: float = RING.end.x
	var z0: float = RING.position.y         # sul (−640)
	var z1: float = RING.end.y              # norte (−560)
	# ---- ruas: principal (asfalto gasto) da ponte até o sul; anel de terra; estrada do farol
	c._road(Vector3(MAIN_X, 0, -516), Vector3(MAIN_X, 0, -700), 8.0)
	c._road(Vector3(x0, 0, z1), Vector3(x1, 0, z1), 7.0, true)
	c._road(Vector3(x1, 0, z1), Vector3(x1, 0, z0), 7.0, true)
	c._road(Vector3(x1, 0, z0), Vector3(x0, 0, z0), 7.0, true)
	c._road(Vector3(x0, 0, z0), Vector3(x0, 0, z1), 7.0, true)
	var lh := lighthouse_pos()
	c._road(Vector3(MAIN_X, 0, -700), Vector3(lh.x - 26.0, 0, lh.z + 6.0), 6.0, true)
	c._road(Vector3(x0, 0, -600), Vector3(W2.ISLAND.position.x + 6.0, 0, -600), 5.0, true)    # até o deque de pesca
	# buracos e remendos na rua principal
	for k in 14:
		var p := Vector3(MAIN_X + r.randf_range(-3.0, 3.0), 0.075, r.randf_range(-690.0, -530.0))
		c._boxr(Vector3(r.randf_range(0.6, 1.6), 0.02, r.randf_range(0.6, 1.4)), Transform3D(Basis(Vector3.UP, r.randf() * PI), p), M.plain(Color(0.3, 0.27, 0.22), 0.95), false)
	# ---- morro pequeno (mantido, mudou de lugar)
	c.hills.append([HILL, 40.0, 16.0])
	c._hill_mesh(HILL, 40.0)
	# ---- comércio na rua principal (lado oeste, de frente para a rua)
	var yw := -PI * 0.5        # fundo da loja para −x (frente olhando a rua, +x)
	var ye := PI * 0.5
	_shop(Transform3D(Basis(Vector3.UP, yw), Vector3(MAIN_X - 6.0, 0, -576.0)), "v_clothes", "BRECHÓ DA CIDA", Color(0.95, 0.45, 0.8), 9.0, 8.0)
	_shop(Transform3D(Basis(Vector3.UP, yw), Vector3(MAIN_X - 6.0, 0, -590.0)), "v_guns", "ARMAS DO TIÃO", Color(0.95, 0.25, 0.15), 9.0, 8.0)
	_shop(Transform3D(Basis(Vector3.UP, yw), Vector3(MAIN_X - 6.0, 0, -604.0)), "v_shop24", "MERCADINHO", Color(0.35, 0.9, 0.4), 10.0, 8.0)
	_shop(Transform3D(Basis(Vector3.UP, yw), Vector3(MAIN_X - 6.0, 0, -619.0)), "v_food", "BAR DO ZÉ", Color(1.0, 0.72, 0.2), 10.0, 8.0)
	# lado leste: oficina, posto de saúde, posto policial
	_workshop(Transform3D(Basis(Vector3.UP, ye), Vector3(MAIN_X + 6.0, 0, -577.0)))
	_clinic(Transform3D(Basis(Vector3.UP, ye), Vector3(MAIN_X + 6.0, 0, -600.0)))
	_police_post(Transform3D(Basis(Vector3.UP, ye), Vector3(MAIN_X + 6.0, 0, -622.0)))
	# ---- barracos dos dois lados do anel (frente a 7 m do eixo da rua)
	var spots: Array = []
	var xs := 128.0
	while xs < x1 - 6.0:
		if absf(xs - MAIN_X) > 14.0:
			spots.append([Vector3(xs, 0, z1 + 7.0), 0.0])          # fora do anel, ao norte (fundo para +z)
			spots.append([Vector3(xs, 0, z0 - 7.0), PI])           # fora do anel, ao sul
			if xs > x0 + 12.0 and xs < x1 - 12.0:
				spots.append([Vector3(xs, 0, z1 - 7.0), PI])       # dentro do anel
				spots.append([Vector3(xs, 0, z0 + 7.0), 0.0])
		xs += r.randf_range(10.5, 13.0)
	var zs := z0 + 14.0
	while zs < z1 - 12.0:
		spots.append([Vector3(x0 - 7.0, 0, zs), -PI * 0.5])
		spots.append([Vector3(x1 + 7.0, 0, zs), PI * 0.5])
		spots.append([Vector3(x0 + 7.0, 0, zs), PI * 0.5])
		spots.append([Vector3(x1 - 7.0, 0, zs), -PI * 0.5])
		zs += r.randf_range(11.0, 13.5)
	var field := Rect2(140.0, -622.0, 46.0, 44.0)           # campinho (bloco oeste)
	var plaza := Rect2(236.0, -620.0, 36.0, 40.0)           # pracinha (bloco leste)
	for sp in spots:
		var p: Vector3 = sp[0]
		if field.grow(4.0).has_point(Vector2(p.x, p.z)) or plaza.grow(4.0).has_point(Vector2(p.x, p.z)):
			continue
		if r.randf() < 0.12:
			_empty_lot(Transform3D(Basis(Vector3.UP, sp[1]), p))
		else:
			_shack(Transform3D(Basis(Vector3.UP, sp[1]), p))
	# casinhas soltas entre o anel e o farol / perto da ponte
	for p2 in [Vector3(160, 0, -668), Vector3(178, 0, -672), Vector3(244, 0, -668), Vector3(262, 0, -674), Vector3(236, 0, -540), Vector3(254, 0, -542), Vector3(272, 0, -540)]:
		_shack(Transform3D(Basis(Vector3.UP, PI if p2.z < -600 else 0.0), p2))
	_field(field)
	_plaza(plaza)
	# postes de madeira com fiação e árvores
	for k in 12:
		var pz := -530.0 - k * 14.0
		# nunca no meio das ruas de terra que cruzam nem na porta da oficina (os carros batiam no poste)
		if absf(pz - z1) < 7.0 or absf(pz - z0) < 7.0 or absf(pz + 577.0) < 6.0:
			continue
		_wood_pole(Vector3(MAIN_X + 4.6, 0, pz))
	for k in 24:
		var tp := Vector3(r.randf_range(W2.ISLAND.position.x + 8, W2.ISLAND.end.x - 50), 0, r.randf_range(W2.ISLAND.position.y + 10, W2.ISLAND.end.y - 8))
		if RING.grow(14.0).has_point(Vector2(tp.x, tp.z)) or absf(tp.x - MAIN_X) < 10.0 or Vector2(tp.x, tp.z).distance_to(HILL) < 44.0 or Vector2(tp.x, tp.z).distance_to(Vector2(lh.x, lh.z)) < 30.0 or (tp.z > -530 and tp.x < 200):
			continue
		_tree(tp)
	# ---- farol
	_lighthouse(lh)
	# ---- pedestres: calçadas em volta do anel e dos dois blocos
	c.village_loops = []
	for lp in [[Vector3(x0 - 4.8, 0.1, z1 + 4.8), Vector3(x1 + 4.8, 0.1, z1 + 4.8), Vector3(x1 + 4.8, 0.1, z0 - 4.8), Vector3(x0 - 4.8, 0.1, z0 - 4.8)],
			[Vector3(x0 + 4.8, 0.1, z1 - 4.8), Vector3(MAIN_X - 4.8, 0.1, z1 - 4.8), Vector3(MAIN_X - 4.8, 0.1, z0 + 4.8), Vector3(x0 + 4.8, 0.1, z0 + 4.8)],
			[Vector3(MAIN_X + 4.8, 0.1, z1 - 4.8), Vector3(x1 - 4.8, 0.1, z1 - 4.8), Vector3(x1 - 4.8, 0.1, z0 + 4.8), Vector3(MAIN_X + 4.8, 0.1, z0 + 4.8)]]:
		c.village_loops.append(c.walk_loops.size())
		c.walk_loops.append(lp)
	return info

# ---------------------------------------------------------------- peças
var _wall_cols := [Color(0.62, 0.34, 0.25), Color(0.66, 0.38, 0.28), Color(0.85, 0.78, 0.6), Color(0.55, 0.7, 0.62), Color(0.8, 0.62, 0.5),
	Color(0.62, 0.66, 0.78), Color(0.88, 0.85, 0.78), Color(0.76, 0.52, 0.55), Color(0.58, 0.55, 0.5)]
func _mat(col: Color, rough := 0.9) -> Material:
	return M.plain(col, rough)

## barraco: paredes de tijolo (ou reboco desbotado com faixa), porta de madeira, janela com grade,
## telhado de zinco de uma água, caixa d'água azul, às vezes laje inacabada com ferros, varal, cadeira
func _shack(base: Transform3D) -> void:
	var w := r.randf_range(5.5, 8.0)
	var d := r.randf_range(5.5, 7.0)
	var H := r.randf_range(2.6, 3.0)
	var wc: Color = _wall_cols[r.randi() % _wall_cols.size()]
	var bricky := r.randf() < 0.45
	var wall: Material = M.brick(Color(1, 1, 1).lerp(Color(0.95, 0.8, 0.75), r.randf())) if bricky else M.plaster(wc)
	var band: Material = M.plaster(wc.darkened(0.45))
	var zc := d * 0.5 + 0.3          # centro da casa: fundo para +z local, frente em z = 0.3
	# piso, fundo e laterais
	c._lb(base, Vector3(w, 0.15, d), Vector3(0, 0.075, zc), M.concrete(Color(0.55, 0.53, 0.5)), true)
	c._lb(base, Vector3(w, H, 0.2), Vector3(0, H * 0.5, zc + d * 0.5), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(-w * 0.5, H * 0.5, zc), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(w * 0.5, H * 0.5, zc), wall, true)
	# frente com porta (1,0 m) deslocada
	var dx := r.randf_range(-w * 0.25, w * 0.25)
	var fz := zc - d * 0.5
	var la := dx - 0.5 + w * 0.5
	var lb2 := w * 0.5 - (dx + 0.5)
	c._lb(base, Vector3(la, H, 0.2), Vector3(-w * 0.5 + la * 0.5, H * 0.5, fz), wall, true)
	c._lb(base, Vector3(lb2, H, 0.2), Vector3(w * 0.5 - lb2 * 0.5, H * 0.5, fz), wall, true)
	c._lb(base, Vector3(1.0, H - 2.1, 0.2), Vector3(dx, 2.1 + (H - 2.1) * 0.5, fz), wall, true)
	c._lb(base, Vector3(w + 0.02, 0.7, 0.22), Vector3(0, 0.35, fz), band, false)       # barra suja embaixo
	# porta entreaberta (madeira) e janela com grade
	c._boxr(Vector3(0.95, 2.05, 0.05), base * Transform3D(Basis(Vector3.UP, -0.9), Vector3(dx - 0.5 + 0.38, 1.03, fz - 0.33)), M.wood(), false)
	var wx := dx + (1.6 if dx < 0.0 else -1.6)
	c._lb(base, Vector3(1.1, 0.9, 0.06), Vector3(wx, 1.55, fz - 0.11), _mat(Color(0.1, 0.12, 0.14), 0.3), false)
	for g in 4:
		c._lb(base, Vector3(0.03, 0.9, 0.03), Vector3(wx - 0.4 + g * 0.27, 1.55, fz - 0.16), _mat(Color(0.2, 0.2, 0.22), 0.4), false)
	# telhado de zinco de uma água (cai para trás) e beiral
	var tilt := 0.2
	var roof_c: Color = [Color(0.5, 0.5, 0.5), Color(0.62, 0.4, 0.28), Color(0.42, 0.44, 0.45), Color(0.5, 0.32, 0.24), Color(0.3, 0.42, 0.5)][r.randi() % 5]
	c._boxr(Vector3(w + 0.8, 0.08, d + 1.0), base * Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(0, H + 0.72, zc - 0.2)), M.zinc(roof_c), true)
	# frestas da laje embaixo do zinco (vê-se a parede subindo em "dente")
	c._lb(base, Vector3(w, 1.3, 0.2), Vector3(0, H + 0.65, fz), wall, false)
	# remendo de lona/telha de outra cor
	if r.randf() < 0.5:
		c._boxr(Vector3(r.randf_range(1.2, 2.2), 0.09, r.randf_range(1.2, 2.0)), base * Transform3D(Basis(Vector3.RIGHT, tilt), Vector3(r.randf_range(-w * 0.3, w * 0.3), H + 0.78, zc + r.randf_range(-1.0, 1.0))), _mat([Color(0.15, 0.3, 0.7), Color(0.55, 0.3, 0.2), Color(0.7, 0.7, 0.7)][r.randi() % 3], 0.6), false)
	if r.randf() < 0.6:
		# caixa d'água azul no telhado
		c._lb(base, Vector3(1.1, 0.9, 1.1), Vector3(w * 0.25, H + 0.85, zc + d * 0.2), _mat(Color(0.15, 0.35, 0.7), 0.5), false)
		c._lb(base, Vector3(1.15, 0.08, 1.15), Vector3(w * 0.25, H + 1.33, zc + d * 0.2), _mat(Color(0.12, 0.28, 0.6), 0.5), false)
	if r.randf() < 0.3:
		# ferros da laje que nunca terminou
		for k in 4:
			c._lb(base, Vector3(0.04, 0.9, 0.04), Vector3(-w * 0.45 + k * 0.3, H + 0.6, zc + d * 0.45), _mat(Color(0.4, 0.25, 0.15), 0.6), false)
	# varal ou cadeira de plástico na frente
	var k2 := r.randf()
	if k2 < 0.35:
		var y := 1.7
		c._lb(base, Vector3(0.05, y, 0.05), Vector3(-w * 0.5 + 0.3, y * 0.5, -1.6), M.wood(), false)
		c._lb(base, Vector3(0.05, y, 0.05), Vector3(w * 0.5 - 0.3, y * 0.5, -1.6), M.wood(), false)
		c._lb(base, Vector3(w - 0.6, 0.02, 0.02), Vector3(0, y - 0.05, -1.6), _mat(Color(0.9, 0.9, 0.9)), false)
		for q in 3:
			var cc := Color.from_hsv(r.randf(), 0.5, 0.85)
			c._lb(base, Vector3(0.6, 0.55, 0.02), Vector3(-w * 0.3 + q * w * 0.3, y - 0.35, -1.6), _mat(cc), false)
	elif k2 < 0.6:
		var pc: Vector3 = base * Vector3(dx + 1.4, 0, -0.9)
		c._chair(pc, base.basis.get_euler().y + PI + r.randf_range(-0.6, 0.6), [Color(0.92, 0.92, 0.9), Color(0.2, 0.35, 0.7), Color(0.85, 0.2, 0.15)][r.randi() % 3])
	elif k2 < 0.72:
		# botijão de gás
		c._lb(base, Vector3(0.36, 0.55, 0.36), Vector3(w * 0.5 - 0.4, 0.28, -0.4), _mat(Color(0.2, 0.3, 0.6), 0.5), false)
	# cerquinha de madeira irregular na frente (com vão na porta)
	if r.randf() < 0.45:
		for q in int(w / 0.55):
			var qx := -w * 0.5 + 0.25 + q * 0.55
			if absf(qx - dx) < 0.9:
				continue
			var hh := r.randf_range(0.8, 1.15)
			c._lb(base, Vector3(0.12, hh, 0.04), Vector3(qx, hh * 0.5, -2.4), M.wood(), false)
		c._col_box(Vector3(w, 1.0, 0.1), base * Transform3D(Basis(), Vector3(0, 0.5, -2.4)))
	# planta para o minimapa
	var corners := PackedVector2Array()
	for q in [Vector3(-w * 0.5, 0, 0.3), Vector3(w * 0.5, 0, 0.3), Vector3(w * 0.5, 0, 0.3 + d), Vector3(-w * 0.5, 0, 0.3 + d)]:
		var wp: Vector3 = base * q
		corners.append(Vector2(wp.x, wp.z))
	c.map_houses.append(corners)

func _empty_lot(base: Transform3D) -> void:
	# terreno baldio: muro de bloco pela metade, entulho, mato
	var blk := _mat(Color(0.6, 0.6, 0.58))
	c._lb(base, Vector3(7.0, 1.2, 0.2), Vector3(0, 0.6, 6.5), blk, true)
	c._lb(base, Vector3(0.2, 0.8, 4.0), Vector3(-3.5, 0.4, 4.5), blk, true)
	for k in 5:
		c._boxr(Vector3(r.randf_range(0.4, 1.0), r.randf_range(0.2, 0.5), r.randf_range(0.4, 1.0)), base * Transform3D(Basis(Vector3.UP, r.randf() * PI), Vector3(r.randf_range(-2.5, 2.5), 0.15, r.randf_range(1.0, 5.0))), _mat(Color(0.5, 0.45, 0.4)), false)
	for k in 6:
		c._lb(base, Vector3(0.5, 0.4, 0.5), Vector3(r.randf_range(-3, 3), 0.2, r.randf_range(0.5, 6.0)), _mat(Color(0.32, 0.45, 0.2)), false)

## loja pequena: casinha com porta larga, toldo de lona, letreiro pintado, balcão e prateleiras
func _shop(base: Transform3D, type: String, name: String, col: Color, w: float, d: float) -> void:
	var H := 3.3
	var wc: Color = [Color(0.88, 0.84, 0.72), Color(0.78, 0.82, 0.72), Color(0.86, 0.72, 0.6)][r.randi() % 3]
	var wall: Material = M.plaster(wc)
	var zc := d * 0.5
	c._lb(base, Vector3(w, 0.15, d), Vector3(0, 0.075, zc), M.concrete(Color(0.6, 0.58, 0.55)), true)
	c._lb(base, Vector3(w, H, 0.2), Vector3(0, H * 0.5, d), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(-w * 0.5, H * 0.5, zc), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(w * 0.5, H * 0.5, zc), wall, true)
	# frente: porta de 2,6 m no meio
	var side := (w - 2.6) * 0.5
	c._lb(base, Vector3(side, H, 0.2), Vector3(-w * 0.5 + side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(side, H, 0.2), Vector3(w * 0.5 - side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(2.6, H - 2.4, 0.2), Vector3(0, 2.4 + (H - 2.4) * 0.5, 0), wall, true)
	c._boxr(Vector3(w + 0.6, 0.08, d + 0.8), base * Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(0, H + 0.3, zc)), M.zinc(Color(0.55, 0.52, 0.5)), true)
	c._lb(base, Vector3(w, 0.7, 0.2), Vector3(0, H + 0.3, 0), wall, false)
	# faixa pintada com o nome e toldo
	c._lb(base, Vector3(w, 0.9, 0.06), Vector3(0, H - 0.4, -0.13), _mat(col.darkened(0.35)), false)
	c._boxr(Vector3(w * 0.85, 0.05, 1.6), base * Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0, 2.55, -0.75)), _mat(col.lerp(Color(0.9, 0.9, 0.85), 0.35), 0.8), false)
	var lb := Label3D.new()
	lb.text = name
	lb.font_size = 64
	lb.pixel_size = 0.0055
	lb.modulate = Color(1, 1, 0.92)
	lb.outline_size = 8
	lb.outline_modulate = Color(0, 0, 0, 0.8)
	lb.double_sided = false
	lb.shaded = false
	lb.transform = base * Transform3D(Basis(Vector3.UP, PI), Vector3(0, H - 0.4, -0.18))
	c.add_child(lb)
	# lâmpada pendurada, prateleiras e balcão
	c._lb(base, Vector3(0.25, 0.25, 0.25), Vector3(0, H - 0.3, zc), M.emissive(Color(1, 0.92, 0.7), 2.0), false)
	for k in 2:
		var sx := -w * 0.5 + 0.45 if k == 0 else w * 0.5 - 0.45
		c._lb(base, Vector3(0.6, 2.0, d - 2.0), Vector3(sx, 1.0, zc + 0.3), M.wood(), true)
		for s in 3:
			for q in 4:
				c._lb(base, Vector3(0.4, 0.3, 0.5), Vector3(sx, 0.55 + s * 0.6, 1.6 + q * (d - 3.0) / 4.0), _mat(Color.from_hsv(r.randf(), 0.55, 0.8), 0.6), false)
	var cnt_l := Vector3(0, 0, d - 2.0)
	c._lb(base, Vector3(2.6, 1.0, 0.7), cnt_l + Vector3(0, 0.5, 0), M.wood(), true)
	c._lb(base, Vector3(2.7, 0.06, 0.8), cnt_l + Vector3(0, 1.03, 0), _mat(Color(0.75, 0.7, 0.6), 0.5), false)
	match type:
		"v_guns":
			for k in 4:
				c._lb(base, Vector3(1.0, 0.12, 0.06), Vector3(-1.5 + k, 2.0, d - 0.15), _mat(Color(0.15, 0.15, 0.16), 0.3), false)
		"v_clothes":
			for k in 5:
				c._lb(base, Vector3(0.5, 0.8, 0.08), Vector3(-1.2 + k * 0.6, 1.8, d - 0.2), _mat(Color.from_hsv(r.randf(), 0.6, 0.75)), false)
		"v_food":
			for k in 2:
				c._table(base * Vector3(-1.6 + k * 3.2, 0, -2.6), Vector2(0.9, 0.9), Color(0.85, 0.2, 0.15))
				c._chair(base * Vector3(-1.6 + k * 3.2, 0, -3.4), base.basis.get_euler().y, Color(0.9, 0.9, 0.88))
	var door: Vector3 = base * Vector3(0, 0.3, -1.2)
	var counter: Vector3 = base * (cnt_l + Vector3(0, 0.3, 0))
	var clerk: Vector3 = base * (cnt_l + Vector3(0, 0.3, 1.0))
	c.shops.append({"type": type, "pos": door, "counter": counter, "clerk": clerk, "center": base * Vector3(0, 0.3, zc),
		"name": name, "col": col, "box": _aabb(base, w, d), "safe": Vector3.INF, "village": true})
	_minimap(base, w, d)

func _aabb(base: Transform3D, w: float, d: float) -> Rect2:
	var rr := Rect2()
	var first := true
	for q in [Vector3(-w * 0.5, 0, 0), Vector3(w * 0.5, 0, 0), Vector3(w * 0.5, 0, d), Vector3(-w * 0.5, 0, d)]:
		var wp: Vector3 = base * q
		if first:
			rr = Rect2(wp.x, wp.z, 0, 0)
			first = false
		else:
			rr = rr.expand(Vector2(wp.x, wp.z))
	return rr

func _minimap(base: Transform3D, w: float, d: float) -> void:
	var corners := PackedVector2Array()
	for q in [Vector3(-w * 0.5, 0, 0), Vector3(w * 0.5, 0, 0), Vector3(w * 0.5, 0, d), Vector3(-w * 0.5, 0, d)]:
		var wp: Vector3 = base * q
		corners.append(Vector2(wp.x, wp.z))
	c.map_houses.append(corners)

## oficina do Beto: galpão aberto na frente (o carro entra), elevador, pneus, ferramentas
func _workshop(base: Transform3D) -> void:
	var w := 9.0
	var d := 12.0
	var H := 4.2
	var wall: Material = M.plaster(Color(0.6, 0.6, 0.57))
	c._lb(base, Vector3(w, 0.12, d), Vector3(0, 0.06, d * 0.5), M.concrete(Color(0.42, 0.41, 0.4)), true)
	c._lb(base, Vector3(w, H, 0.2), Vector3(0, H * 0.5, d), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(-w * 0.5, H * 0.5, d * 0.5), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(w * 0.5, H * 0.5, d * 0.5), wall, true)
	c._boxr(Vector3(w + 0.8, 0.08, d + 1.0), base * Transform3D(Basis(Vector3.RIGHT, 0.08), Vector3(0, H + 0.3, d * 0.5 - 0.3)), _mat(Color(0.5, 0.52, 0.54), 0.5), true)
	c._lb(base, Vector3(w, 0.9, 0.2), Vector3(0, H - 0.45, 0), _mat(Color(0.85, 0.5, 0.1)), false)
	var lb := Label3D.new()
	lb.text = "OFICINA DO BETO"
	lb.font_size = 64
	lb.pixel_size = 0.0055
	lb.modulate = Color(1, 1, 0.92)
	lb.outline_size = 8
	lb.double_sided = false
	lb.shaded = false
	lb.transform = base * Transform3D(Basis(Vector3.UP, PI), Vector3(0, H - 0.45, -0.13))
	c.add_child(lb)
	# elevador (duas rampas amarelas rente ao chão), pneus empilhados, bancada, tambor de óleo
	for s in [-1.0, 1.0]:
		c._lb(base, Vector3(0.6, 0.05, 4.2), Vector3(s * 0.9, 0.14, d * 0.55), _mat(Color(0.9, 0.75, 0.1), 0.5), false)
	for k in 5:
		c._lb(base, Vector3(0.7, 0.25, 0.7), Vector3(-w * 0.5 + 0.6, 0.13 + k * 0.26, d - 1.0), _mat(Color(0.08, 0.08, 0.08), 0.8), false)
	c._lb(base, Vector3(0.7, 1.0, 2.4), Vector3(w * 0.5 - 0.5, 0.5, d - 2.0), M.wood(), true)
	c._lb(base, Vector3(0.6, 0.9, 0.6), Vector3(w * 0.5 - 0.6, 0.45, 1.6), _mat(Color(0.15, 0.3, 0.55), 0.5), false)
	c._lb(base, Vector3(0.3, 0.3, 0.3), Vector3(0, H - 0.4, d * 0.5), M.emissive(Color(1, 0.95, 0.8), 2.0), false)
	var door: Vector3 = base * Vector3(0, 0.3, -1.5)
	var center: Vector3 = base * Vector3(0, 0.3, d * 0.55)
	c.shops.append({"type": "v_tuning", "pos": door, "counter": base * Vector3(w * 0.5 - 1.2, 0.3, d - 2.0), "clerk": base * Vector3(w * 0.5 - 1.8, 0.3, d - 3.2),
		"center": center, "name": "OFICINA DO BETO", "col": Color(1.0, 0.55, 0.1), "box": _aabb(base, w, d), "safe": Vector3.INF, "village": true})
	_minimap(base, w, d)

## Posto de Saúde: recepção, 3 macas, cruz vermelha, ambulância velha estacionada ao lado
func _clinic(base: Transform3D) -> void:
	var w := 12.0
	var d := 10.0
	var H := 3.4
	var wall: Material = M.plaster(Color(0.95, 0.95, 0.92))
	var stripe := _mat(Color(0.2, 0.55, 0.35))
	c._lb(base, Vector3(w, 0.15, d), Vector3(0, 0.075, d * 0.5), M.concrete(Color(0.82, 0.82, 0.8)), true)
	c._lb(base, Vector3(w, H, 0.2), Vector3(0, H * 0.5, d), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(-w * 0.5, H * 0.5, d * 0.5), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(w * 0.5, H * 0.5, d * 0.5), wall, true)
	var side := (w - 2.4) * 0.5
	c._lb(base, Vector3(side, H, 0.2), Vector3(-w * 0.5 + side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(side, H, 0.2), Vector3(w * 0.5 - side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(2.4, H - 2.4, 0.2), Vector3(0, 2.4 + (H - 2.4) * 0.5, 0), wall, true)
	c._lb(base, Vector3(w + 0.02, 0.5, 0.22), Vector3(0, 0.9, 0), stripe, false)
	c._lb(base, Vector3(w + 0.5, 0.2, d + 0.5), Vector3(0, H + 0.1, d * 0.5), _mat(Color(0.7, 0.7, 0.68)), true)
	# parede interna: recepção na frente, enfermaria atrás
	c._lb(base, Vector3(w * 0.5 - 1.2, H, 0.15), Vector3(-w * 0.25 - 0.6, H * 0.5, 4.0), wall, true)
	c._lb(base, Vector3(w * 0.5 - 1.2, H, 0.15), Vector3(w * 0.25 + 0.6, H * 0.5, 4.0), wall, true)
	c._lb(base, Vector3(2.0, 1.05, 0.6), Vector3(-3.0, 0.53, 2.0), M.wood(), true)
	for k in 4:
		c._chair(base * Vector3(2.0 + k * 0.7, 0, 1.2), base.basis.get_euler().y + PI, Color(0.2, 0.5, 0.75))
	var beds: Array = []
	for k in 3:
		var bp: Vector3 = base * Vector3(-3.6 + k * 3.6, 0, 7.6)
		c._hbed(bp, base.basis.get_euler().y + PI)
		beds.append(bp + Vector3(0, 0.75, 0))
	for k in 2:
		c._lb(base, Vector3(0.3, 0.3, 0.3), Vector3(-3.0 + k * 6.0, H - 0.3, 6.0), M.emissive(Color(0.9, 0.95, 1.0), 2.2), false)
	# cruz vermelha e placa
	var cx: Vector3 = Vector3(0, H + 0.9, -0.05)
	c._lb(base, Vector3(1.4, 1.4, 0.12), cx, _mat(Color(0.97, 0.97, 0.97)), false)
	c._lb(base, Vector3(1.1, 0.32, 0.14), cx, M.emissive(Color(0.9, 0.1, 0.1), 1.2), false)
	c._lb(base, Vector3(0.32, 1.1, 0.14), cx, M.emissive(Color(0.9, 0.1, 0.1), 1.2), false)
	var lb := Label3D.new()
	lb.text = "POSTO DE SAÚDE"
	lb.font_size = 56
	lb.pixel_size = 0.0055
	lb.modulate = Color(0.15, 0.45, 0.25)
	lb.outline_size = 6
	lb.outline_modulate = Color(1, 1, 1, 0.9)
	lb.double_sided = false
	lb.shaded = false
	lb.transform = base * Transform3D(Basis(Vector3.UP, PI), Vector3(0, H - 0.45, -0.13))
	c.add_child(lb)
	info["clinic"] = {"pos": base * Vector3(0, 0.3, -2.5), "beds": beds, "reception": base * Vector3(-3.0, 0.3, 2.9),
		"amb": [base * Vector3(-w * 0.5 - 3.2, 0.8, 3.0), base.basis.get_euler().y + PI]}
	_minimap(base, w, d)

## Posto Policial: balcão, mesa do sargento, uma cela, viatura da roça estacionada
func _police_post(base: Transform3D) -> void:
	var w := 11.0
	var d := 9.0
	var H := 3.3
	var wall: Material = M.plaster(Color(0.88, 0.82, 0.68))
	var trim := _mat(Color(0.3, 0.25, 0.15))
	c._lb(base, Vector3(w, 0.15, d), Vector3(0, 0.075, d * 0.5), M.concrete(Color(0.6, 0.58, 0.55)), true)
	c._lb(base, Vector3(w, H, 0.2), Vector3(0, H * 0.5, d), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(-w * 0.5, H * 0.5, d * 0.5), wall, true)
	c._lb(base, Vector3(0.2, H, d), Vector3(w * 0.5, H * 0.5, d * 0.5), wall, true)
	var side := (w - 2.0) * 0.5
	c._lb(base, Vector3(side, H, 0.2), Vector3(-w * 0.5 + side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(side, H, 0.2), Vector3(w * 0.5 - side * 0.5, H * 0.5, 0), wall, true)
	c._lb(base, Vector3(2.0, H - 2.3, 0.2), Vector3(0, 2.3 + (H - 2.3) * 0.5, 0), wall, true)
	c._lb(base, Vector3(w + 0.02, 0.6, 0.22), Vector3(0, 0.3, 0), trim, false)
	c._lb(base, Vector3(w + 0.6, 0.2, d + 0.6), Vector3(0, H + 0.1, d * 0.5), trim, true)
	c._lb(base, Vector3(2.4, 1.05, 0.6), Vector3(2.5, 0.53, 2.5), M.wood(), true)
	c._table(base * Vector3(-2.5, 0, 3.0), Vector2(1.4, 0.8), Color(0.45, 0.32, 0.2))
	c._chair(base * Vector3(-2.5, 0, 3.8), base.basis.get_euler().y + PI)
	# cela com grades nos fundos (porta aberta)
	var bars := _mat(Color(0.25, 0.25, 0.27), 0.4)
	for k in 12:
		var bx := -w * 0.5 + 0.6 + k * 0.38
		if k >= 9:
			continue      # vão da porta
		c._lb(base, Vector3(0.05, H - 0.2, 0.05), Vector3(bx, (H - 0.2) * 0.5, 6.0), bars, false)
	c._col_box(Vector3(3.4, H, 0.1), base * Transform3D(Basis(), Vector3(-w * 0.5 + 1.9, H * 0.5, 6.0)))
	c._lb(base, Vector3(1.9, 0.4, 0.8), Vector3(-w * 0.5 + 1.2, 0.2, 8.0), _mat(Color(0.5, 0.5, 0.48)), true)
	c._lb(base, Vector3(0.3, 0.3, 0.3), Vector3(0, H - 0.3, 4.5), M.emissive(Color(1, 0.95, 0.8), 2.0), false)
	# luz azul e placa
	c._lb(base, Vector3(0.5, 0.3, 0.3), Vector3(0, H + 0.4, -0.05), M.emissive(Color(0.15, 0.35, 1.0), 1.8), false)
	var lb := Label3D.new()
	lb.text = "POSTO POLICIAL"
	lb.font_size = 56
	lb.pixel_size = 0.0055
	lb.modulate = Color(1, 0.95, 0.8)
	lb.outline_size = 8
	lb.double_sided = false
	lb.shaded = false
	lb.transform = base * Transform3D(Basis(Vector3.UP, PI), Vector3(0, H - 0.45, -0.13))
	c.add_child(lb)
	info["police"] = {"pos": base * Vector3(0, 0.3, -2.5), "garage_out": base * Vector3(w * 0.5 + 3.5, 0.3, -3.0), "cell": base * Vector3(-w * 0.5 + 1.6, 0.3, 7.6),
		"cars": [[base * Vector3(w * 0.5 + 3.2, 0.8, 3.5), base.basis.get_euler().y + PI]]}
	_minimap(base, w, d)

## campinho de terra com traves de madeira
func _field(rc: Rect2) -> void:
	var cen := Vector3(rc.get_center().x, 0, rc.get_center().y)
	c._box(Vector3(rc.size.x, 0.04, rc.size.y), cen + Vector3(0, 0.06, 0), _mat(Color(0.55, 0.42, 0.28), 0.97), false)
	for s in [-1.0, 1.0]:
		var g := cen + Vector3(0, 0, s * (rc.size.y * 0.5 - 2.0))
		c._box(Vector3(0.15, 2.0, 0.15), g + Vector3(-2.5, 1.0, 0), M.wood(), true)
		c._box(Vector3(0.15, 2.0, 0.15), g + Vector3(2.5, 1.0, 0), M.wood(), true)
		c._box(Vector3(5.15, 0.15, 0.15), g + Vector3(0, 2.0, 0), M.wood(), false)
	for k in 4:
		c._box(Vector3(2.4, 0.45, 0.5), cen + Vector3(rc.size.x * 0.5 + 1.0, 0.22, -9.0 + k * 6.0), M.wood(), true)

## pracinha: chão de cimento rachado, árvore grande, bancos, orelhão, igrejinha
func _plaza(rc: Rect2) -> void:
	var cen := Vector3(rc.get_center().x, 0, rc.get_center().y)
	c._box(Vector3(rc.size.x, 0.1, rc.size.y), cen + Vector3(0, 0.05, 0), M.concrete(Color(0.42, 0.41, 0.39)), true)
	_tree(cen, 1.5)
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		var p := cen + Vector3(cos(a), 0, sin(a)) * 5.0
		c._boxr(Vector3(1.8, 0.12, 0.5), Transform3D(Basis(Vector3.UP, -a), p + Vector3(0, 0.48, 0)), M.wood(), true)
		c._boxr(Vector3(0.15, 0.45, 0.4), Transform3D(Basis(Vector3.UP, -a), p + Vector3(0, 0.22, 0)), _mat(Color(0.4, 0.4, 0.4)), false)
	# orelhão
	var op := cen + Vector3(rc.size.x * 0.5 - 2.0, 0, rc.size.y * 0.5 - 2.0)
	c._box(Vector3(0.12, 2.0, 0.12), op + Vector3(0, 1.0, 0), _mat(Color(0.3, 0.3, 0.3)), true)
	c._box(Vector3(1.0, 1.0, 1.0), op + Vector3(0, 2.1, 0), _mat(Color(0.95, 0.6, 0.1), 0.5), false)
	# igrejinha no fundo da praça
	var ip := Vector3(cen.x, 0, rc.position.y + 5.0)
	var ib := Transform3D(Basis(Vector3.UP, PI), ip)
	var iw := _mat(Color(0.95, 0.93, 0.86))
	c._lb(ib, Vector3(7.0, 4.5, 9.0), Vector3(0, 2.25, -4.5), iw, true)
	c._roof(ib, 7.0, 9.0, 4.5, _mat(Color(0.6, 0.3, 0.2), 0.7), 0.6, iw)
	c._lb(ib, Vector3(2.2, 3.0, 2.2), Vector3(0, 6.0, -0.9), iw, true)
	c._lb(ib, Vector3(0.12, 1.4, 0.12), Vector3(0, 8.2, -0.9), _mat(Color(0.3, 0.25, 0.2)), false)
	c._lb(ib, Vector3(0.8, 0.12, 0.12), Vector3(0, 8.5, -0.9), _mat(Color(0.3, 0.25, 0.2)), false)
	c._lb(ib, Vector3(1.4, 2.4, 0.1), Vector3(0, 1.2, 0.02), M.wood(), false)

func _tree(p: Vector3, s := 1.0) -> void:
	var th := r.randf_range(2.2, 3.2) * s
	c._box(Vector3(0.4, th, 0.4) * Vector3(s, 1, s), p + Vector3(0, th * 0.5, 0), _mat(Color(0.35, 0.24, 0.15)), true)
	var g: Color = [Color(0.2, 0.42, 0.18), Color(0.26, 0.48, 0.2), Color(0.3, 0.45, 0.16)][r.randi() % 3]
	c._boxr(Vector3(3.2, 2.0, 3.2) * s, Transform3D(Basis(Vector3.UP, r.randf() * PI), p + Vector3(0, th + 0.8 * s, 0)), _mat(g), false)
	c._boxr(Vector3(2.2, 1.4, 2.2) * s, Transform3D(Basis(Vector3.UP, r.randf() * PI), p + Vector3(0, th + 2.0 * s, 0)), _mat(g.lightened(0.08)), false)

func _wood_pole(p: Vector3) -> void:
	c._box(Vector3(0.22, 7.5, 0.22), p + Vector3(0, 3.75, 0), _mat(Color(0.38, 0.28, 0.18)), true)
	c._box(Vector3(1.6, 0.12, 0.12), p + Vector3(0, 7.0, 0), _mat(Color(0.38, 0.28, 0.18)), false)
	c._box(Vector3(0.03, 0.03, 14.0), p + Vector3(0.6, 6.85, -7.0), _mat(Color(0.08, 0.08, 0.08)), false)
	c._box(Vector3(0.03, 0.03, 14.0), p + Vector3(-0.6, 6.85, -7.0), _mat(Color(0.08, 0.08, 0.08)), false)

# ---------------------------------------------------------------- farol
## torre listrada de vermelho e branco (cilindros), casa do faroleiro, escada em caracol por fora
## (degraus com colisão, corrimão) até a galeria com guarda-corpo, sala da lanterna de vidro com a
## lâmpada e o facho que gira à noite (info.lh_beam)
func _lighthouse(lh: Vector3) -> void:
	var R := 3.0
	var white := _mat(Color(0.95, 0.95, 0.93), 0.6)
	var red := _mat(Color(0.8, 0.12, 0.1), 0.6)
	var dark := _mat(Color(0.16, 0.17, 0.18), 0.4)
	var metal := M.plain(Color(0.25, 0.27, 0.28), 0.4, 0.6)
	# rochas da base e plataforma
	for k in 10:
		var a := TAU * k / 10.0 + r.randf() * 0.3
		var rp := lh + Vector3(cos(a), 0, sin(a)) * r.randf_range(7.5, 9.5)
		var rs := r.randf_range(1.2, 2.4)
		c._boxr(Vector3(rs, rs * 0.7, rs * 0.9), Transform3D(Basis(Vector3.UP, r.randf() * PI), rp + Vector3(0, rs * 0.2, 0)), M.rock(), true)
	_cyl(lh + Vector3(0, 0.25, 0), 6.2, 6.4, 0.5, M.concrete(Color(0.6, 0.6, 0.58)), true)
	# torre em 6 faixas
	var band_h := LH_H / 6.0
	for i in 6:
		_cyl(lh + Vector3(0, 0.5 + band_h * (i + 0.5), 0), R, R, band_h, white if i % 2 == 0 else red, false)
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = R
	cy.height = LH_H
	cs.shape = cy
	cs.position = lh + Vector3(0, LH_H * 0.5 + 0.5, 0)
	c.body.add_child(cs)
	# porta e janelinhas
	c._box(Vector3(1.2, 2.2, 0.2), lh + Vector3(0, 1.6, -R + 0.05), M.wood(), false)
	for k in 4:
		var a2 := PI * 0.5 + k * 1.3
		c._boxr(Vector3(0.6, 0.9, 0.1), Transform3D(Basis(Vector3.UP, -a2 + PI * 0.5), lh + Vector3(cos(a2) * (R + 0.02), 5.0 + k * 4.5, sin(a2) * (R + 0.02))), dark, false)
	# escada em caracol por fora: degraus (colisão), coluna externa e corrimão
	var steps := 96
	var turns := 4.0
	var rise := LH_H / steps
	var a0 := PI * 0.5             # começa do lado da vila (a porta fica do outro lado, por baixo)
	var r_in := R
	var r_out := R + 1.7
	for k in steps:
		var a := a0 + TAU * turns * float(k) / steps
		var y := 0.5 + rise * (k + 1)
		var rm := (r_in + r_out) * 0.5
		var p := lh + Vector3(cos(a) * rm, y - 0.1, sin(a) * rm)
		var b := Basis(Vector3.UP, -a)
		c._boxr(Vector3(r_out - r_in, 0.2, 1.05), Transform3D(b, p), metal, true)
		# corrimão: poste a cada 2 degraus + parede invisível de proteção
		var po := lh + Vector3(cos(a) * (r_out - 0.05), y + 0.5, sin(a) * (r_out - 0.05))
		if k % 2 == 0:
			c._boxr(Vector3(0.05, 1.0, 0.05), Transform3D(b, po), metal, false)
		c._boxr(Vector3(0.06, 0.06, 0.8), Transform3D(b, po + Vector3(0, 0.5, 0)), metal, false)
		c._col_box(Vector3(0.1, 1.3, 0.8), Transform3D(b, po + Vector3(0, 0.15, 0)))
	# galeria lá em cima: disco central + anel em segmentos (abertura onde a escada chega)
	var gy := 0.5 + LH_H
	_cyl(lh + Vector3(0, gy - 0.15, 0), R + 0.05, R + 0.05, 0.3, dark, true)
	var a_end := a0 + TAU * turns
	var segs := 20
	for k in segs:
		var a := TAU * (k + 0.5) / segs
		var da := wrapf(a - a_end, -PI, PI)
		var rm2 := (R + 4.9) * 0.5
		var b := Basis(Vector3.UP, -a)
		var p := lh + Vector3(cos(a) * rm2, gy - 0.15, sin(a) * rm2)
		if da > -2.2 and da < 0.12:
			continue          # abertura por onde a escada chega (sem bater a cabeça)
		c._boxr(Vector3(4.9 - R, 0.3, TAU * 4.9 / segs + 0.05), Transform3D(b, p), dark, true)
		var gp := lh + Vector3(cos(a) * 4.8, gy + 0.55, sin(a) * 4.8)
		c._boxr(Vector3(0.06, 1.1, 0.06), Transform3D(b, gp), metal, false)
		c._boxr(Vector3(0.06, 0.06, TAU * 4.8 / segs + 0.05), Transform3D(b, gp + Vector3(0, 0.55, 0)), metal, false)
		c._col_box(Vector3(0.12, 1.2, TAU * 4.8 / segs), Transform3D(b, gp))
	# sala da lanterna: vidro, lâmpada, telhado em cúpula escura, para-raios
	var glass := M.plain(Color(0.6, 0.8, 0.9), 0.05, 0.2).duplicate()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.6, 0.85, 0.95, 0.3)
	_cyl(lh + Vector3(0, gy + 1.4, 0), 2.2, 2.2, 2.8, glass, true)
	_cyl(lh + Vector3(0, gy + 0.3, 0), 2.25, 2.25, 0.6, red, false)
	_cyl(lh + Vector3(0, gy + 1.4, 0), 0.7, 0.7, 1.2, M.emissive(Color(1.0, 0.92, 0.6), 4.0), false)
	_cyl(lh + Vector3(0, gy + 3.1, 0), 0.3, 2.5, 0.8, red, false)
	_cyl(lh + Vector3(0, gy + 3.7, 0), 0.06, 0.06, 1.4, metal, false)
	# facho de luz (gira à noite)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 5.0
	cm.height = 60.0
	beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(1.0, 0.95, 0.7, 0.12)
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var piv := Node3D.new()
	piv.position = lh + Vector3(0, gy + 1.4, 0)
	c.add_child(piv)
	beam.rotation.z = PI * 0.5
	beam.position = Vector3(30.0, 0, 0)
	piv.add_child(beam)
	piv.visible = false
	# casa do faroleiro (fechada) com cerquinha
	var hb := Transform3D(Basis(Vector3.UP, PI * 0.5), lh + Vector3(-16.0, 0, -2.0))
	var hw := _mat(Color(0.93, 0.92, 0.88))
	c._lb(hb, Vector3(7.0, 3.0, 6.0), Vector3(0, 1.5, 0), hw, true)
	c._roof(hb, 7.0, 6.0, 3.0, red, 0.55, hw)
	c._lb(hb, Vector3(1.1, 2.1, 0.08), Vector3(-1.5, 1.05, -3.04), M.wood(), false)
	for xx in [0.8, 2.4]:
		c._lb(hb, Vector3(1.0, 0.9, 0.07), Vector3(xx, 1.7, -3.04), _mat(Color(0.2, 0.28, 0.35), 0.1), false)
	c._sign("FAROL DA VILA", lh + Vector3(-7.0, 2.2, -6.0), PI, Color(1, 1, 0.9), 44)
	c._box(Vector3(0.12, 2.0, 0.12), lh + Vector3(-7.0, 1.0, -6.05), M.wood(), false)
	info["lh"] = {"pos": lh, "top": lh + Vector3(0, gy, 0), "R": R, "gallery_r": 4.9, "a_end": a_end, "beam": piv, "door": lh + Vector3(0, 0.6, -R - 1.2)}
	var corners := PackedVector2Array()
	for a3 in 8:
		corners.append(Vector2(lh.x + cos(TAU * a3 / 8.0) * R, lh.z + sin(TAU * a3 / 8.0) * R))
	c.map_houses.append(corners)

func _cyl(p: Vector3, rt: float, rb: float, h: float, mat: Material, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = 20
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = p
	c.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		cy.radius = maxf(rt, rb)
		cy.height = h
		cs.shape = cy
		cs.position = p
		c.body.add_child(cs)
