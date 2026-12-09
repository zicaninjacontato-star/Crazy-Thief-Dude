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
const LH_H := 24.0
const HOME_NEAR := Vector3(186.0, 0.0, -545.0)          # Lote 45: casa inicial do jogador (perto da ponte)                                    # altura da galeria do farol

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

## carros velhos estacionados (pontos fixos): no estacionamento de terra ao lado da rua principal
static func parked_spots() -> Array:
	return [[Vector3(176, 0, -701), 0.0], [Vector3(184, 0, -701), 0.0], [Vector3(192, 0, -701), PI], [Vector3(200, 0, -701), PI]]

static func in_village(p: Vector3) -> bool:
	return W2.ISLAND.grow(6.0).has_point(Vector2(p.x, p.z))

## (Lote 35) grade de ruas da vila: [a, b, largura, terra]. Todas se cruzam de verdade (sem pontas
## soltas: as de fora fecham o contorno), a principal é de asfalto gasto
const XS := [52.0, 80.0, 120.0, 165.0, 210.0, 280.0, 315.0]
const ZS := [-530.0, -560.0, -600.0, -640.0, -680.0, -722.0]
static func streets() -> Array:
	return [
		[Vector3(MAIN_X, 0, -516), Vector3(MAIN_X, 0, -722), 8.0, false],     # rua principal (da ponte ao sul)
		[Vector3(52, 0, -530), Vector3(315, 0, -530), 8.0, false],          # rua de cima (asfalto)
		[Vector3(52, 0, -560), Vector3(315, 0, -560), 7.0, true],
		[Vector3(40, 0, -600), Vector3(315, 0, -600), 6.0, true],           # vai até o deque de pesca
		[Vector3(52, 0, -640), Vector3(315, 0, -640), 7.0, true],
		[Vector3(120, 0, -680), Vector3(315, 0, -680), 7.0, true],
		[Vector3(165, 0, -722), Vector3(250, 0, -722), 6.0, true],          # estrada do farol
		[Vector3(52, 0, -530), Vector3(52, 0, -640), 6.0, true],
		[Vector3(80, 0, -530), Vector3(80, 0, -640), 6.0, true],
		[Vector3(120, 0, -530), Vector3(120, 0, -680), 7.0, true],
		[Vector3(165, 0, -530), Vector3(165, 0, -722), 6.0, true],
		[Vector3(280, 0, -530), Vector3(280, 0, -716), 7.0, true],
		[Vector3(315, 0, -530), Vector3(315, 0, -680), 6.0, true]]

var occ: Array = []          # retângulos ocupados (casas, lojas, ruas, praça...)

func _free(rc: Rect2) -> bool:
	var inner := Rect2(W2.ISLAND.position + Vector2(9, 9), W2.ISLAND.size - Vector2(18, 18))
	if not inner.encloses(rc):
		return false
	var cen := rc.get_center()
	if cen.distance_to(HILL) < 41.0 + rc.size.length() * 0.35:
		return false
	var lh := lighthouse_pos()
	if cen.distance_to(Vector2(lh.x, lh.z)) < 13.0 + rc.size.length() * 0.35:
		return false
	for o in occ:
		if (o as Rect2).intersects(rc):
			return false
	return true

## retângulo (no mundo) de um prédio de frente para a rua: local x ±hw, z de z0 a z1
func _foot(base: Transform3D, hw: float, z0: float, z1: float) -> Rect2:
	var rr := Rect2()
	var first := true
	for q in [Vector3(-hw, 0, z0), Vector3(hw, 0, z0), Vector3(hw, 0, z1), Vector3(-hw, 0, z1)]:
		var wp: Vector3 = base * q
		if first:
			rr = Rect2(wp.x, wp.z, 0, 0)
			first = false
		else:
			rr = rr.expand(Vector2(wp.x, wp.z))
	return rr

## prédio de frente para a rua: ponto da rua + normal (para fora da rua) + recuo
static func front(p: Vector3, n: Vector3, off: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, atan2(n.x, n.z)), p + n * off)

func build(city) -> Dictionary:
	c = city
	r.seed = 3434
	occ = []
	# ---- ruas (o city desenha tudo junto no fim, com cruzamentos de piso único)
	for st in streets():
		c._road(st[0], st[1], st[2], st[3])
		var a: Vector3 = st[0]
		var b: Vector3 = st[1]
		var hw: float = st[2] * 0.5 + 0.8
		var rr := Rect2(minf(a.x, b.x) - hw, minf(a.z, b.z) - hw, absf(a.x - b.x) + hw * 2.0, absf(a.z - b.z) + hw * 2.0)
		occ.append(rr)
		_road_rects.append(rr)
	var lh := lighthouse_pos()
	# buracos e remendos na rua principal
	for k in 16:
		var p := Vector3(MAIN_X + r.randf_range(-3.0, 3.0), 0.1, r.randf_range(-715.0, -525.0))
		c._boxr(Vector3(r.randf_range(0.6, 1.6), 0.02, r.randf_range(0.6, 1.4)), Transform3D(Basis(Vector3.UP, r.randf() * PI), p), M.plain(Color(0.3, 0.27, 0.22), 0.95), false)
	# ---- morro pequeno (mantido)
	c.hills.append([HILL, 40.0, 16.0])
	c._hill_mesh(HILL, 40.0)
	# ---- comércio espalhado pela vila (cada loja numa rua diferente)
	var N := Vector3(0, 0, 1)
	var S := Vector3(0, 0, -1)
	var E := Vector3(1, 0, 0)
	var Wd := Vector3(-1, 0, 0)
	_shop(front(Vector3(140, 0, -530), N, 6.5), "v_clothes", "BRECHÓ DA CIDA", Color(0.95, 0.45, 0.8), 9.0, 8.0)
	_shop(front(Vector3(298, 0, -640), S, 6.0), "v_guns", "ARMAS DO TIÃO", Color(0.95, 0.25, 0.15), 9.0, 8.0)
	_shop(front(Vector3(MAIN_X, 0, -582), Wd, 6.5), "v_shop24", "MERCADINHO", Color(0.35, 0.9, 0.4), 10.0, 8.0)
	_shop(front(Vector3(100, 0, -600), S, 7.0), "v_food", "BAR DO ZÉ", Color(1.0, 0.72, 0.2), 10.0, 8.0)
	_workshop(front(Vector3(244, 0, -680), N, 6.0))
	_clinic(front(Vector3(MAIN_X, 0, -657), E, 6.5))
	_police_post(front(Vector3(298, 0, -560), S, 6.0))
	# comércio de enfeite (sem balcão): padaria, barbearia, lan house, açougue, salão, depósito de gás
	_shop(front(Vector3(MAIN_X, 0, -544), E, 6.5), "", "PADARIA PÃO QUENTE", Color(0.9, 0.6, 0.25), 9.0, 7.0)
	_shop(front(Vector3(MAIN_X, 0, -620), Wd, 6.5), "", "BARBEARIA DO NEGO", Color(0.25, 0.5, 0.95), 8.0, 7.0)
	_shop(front(Vector3(250, 0, -530), S, 6.5), "", "LAN HOUSE", Color(0.5, 0.95, 0.9), 9.0, 7.0)
	_shop(front(Vector3(140, 0, -640), N, 6.0), "", "AÇOUGUE BOI GORDO", Color(0.85, 0.15, 0.15), 8.0, 7.0)
	_shop(front(Vector3(66, 0, -560), N, 6.0), "", "SALÃO DA RÔ", Color(0.95, 0.4, 0.75), 8.0, 7.0)
	_shop(front(Vector3(298, 0, -680), N, 6.0), "", "DEPÓSITO DE GÁS", Color(0.95, 0.85, 0.2), 8.0, 7.0)
	# ---- campinho, pracinha com igreja, ferro-velho, estacionamento
	var field := Rect2(126.0, -595.0, 30.0, 30.0)
	var plaza := Rect2(220.0, -596.0, 52.0, 31.0)
	occ.append(field.grow(1.0))
	occ.append(plaza.grow(1.0))
	_field(field)
	_plaza(plaza)
	var junk := Rect2(286.0, -712.0, 25.0, 27.0)
	occ.append(junk.grow(1.5))
	_junkyard(junk)
	var lot := Rect2(171.0, -712.0, 34.0, 24.0)
	occ.append(lot.grow(0.5))
	_parking(lot)
	# Lote 54: esconderijo da Gangue Verde na cidade velha (quarteirão x 120..165, z −680..−640;
	# portão para a rua z = −640). Reservado antes dos barracos; sem sorteio próprio
	var gden := Vector2(142.5, -660.0)
	occ.append(Rect2(gden - Vector2(15.5, 15.5), Vector2(31.0, 31.0)))
	c._gang_den(gden.x, gden.y, "g", 0.0, [Vector3(130, 0, -640), Vector3(155, 0, -640), Vector3(120, 0, -655), Vector3(120, 0, -670), Vector3(165, 0, -655), Vector3(165, 0, -672), Vector3(142, 0, -680), Vector3(100, 0, -640), Vector3(185, 0, -640)])
	# ---- farol (reserva a casa do faroleiro)
	_lighthouse(lh)
	occ.append(Rect2(lh.x - 21.0, lh.z - 8.0, 12.0, 12.0))
	# ---- barracos: dos dois lados de todas as ruas, onde couber (a cada ~11 m)
	for st in streets():
		var a: Vector3 = st[0]
		var b: Vector3 = st[1]
		var dirv := (b - a).normalized()
		var L := a.distance_to(b)
		for sg in [-1.0, 1.0]:
			var n: Vector3 = Vector3(-dirv.z, 0, dirv.x) * sg
			var t := 9.0
			while t < L - 6.0:
				var w := r.randf_range(5.5, 8.0)
				var d := r.randf_range(5.5, 7.0)
				var base := front(a + dirv * t, n, st[2] * 0.5 + 3.6)
				var fr := _foot(base, w * 0.5 + 0.4, -2.6, d + 0.8)
				if _free(fr):
					occ.append(fr)
					if r.randf() < 0.1:
						_empty_lot(base)
					else:
						var dx := _shack(base, w, d)
						# Lote 45: a casinha do jogador (novo jogo começa aqui) = o 1º barraco perto da
						# entrada da vila; mobília sem sorteio (o mapa não muda)
						if not info.has("home") and base.origin.distance_to(HOME_NEAR) < 26.0 and st[2] >= 7.0:
							info["home"] = {"base": base, "w": w, "d": d, "dx": dx, "street": st}
					t += w + r.randf_range(2.5, 4.5)
				else:
					t += 2.0
	# ---- miolo dos quarteirões: hortas, quintais, galinheiros, entulho e árvores
	for k in 420:
		var p := Vector2(r.randf_range(52.0, 330.0), r.randf_range(-746.0, -498.0))
		var kind := r.randf()
		var sz := Vector2(3.2, 3.2) if kind < 0.55 else Vector2(4.5, 3.5)
		var rc := Rect2(p - sz * 0.5, sz)
		if not _free(rc):
			continue
		occ.append(rc)
		if kind < 0.55:
			_tree(Vector3(p.x, 0, p.y), r.randf_range(0.8, 1.15))
		elif kind < 0.68:
			_garden(Vector3(p.x, 0, p.y))
		elif kind < 0.8:
			_shed(Vector3(p.x, 0, p.y))
		elif kind < 0.9:
			_rubble(Vector3(p.x, 0, p.y))
		else:
			_coop(Vector3(p.x, 0, p.y))
	# ---- morro: mata fechada nas encostas e uma cruz no topo
	for k in 70:
		var a := r.randf() * TAU
		var rr := sqrt(r.randf()) * 34.0
		var hp := Vector3(HILL.x + cos(a) * rr, 0, HILL.y + sin(a) * rr)
		if not W2.ISLAND.grow(-10.0).has_point(Vector2(hp.x, hp.z)):
			continue
		hp.y = c.hill_h(hp.x, hp.z) - 0.2
		_tree(hp, r.randf_range(0.8, 1.25))
	var top := Vector3(HILL.x, c.hill_h(HILL.x, HILL.y), HILL.y)
	c._box(Vector3(0.35, 5.0, 0.35), top + Vector3(0, 2.3, 0), M.wood(), true)
	c._box(Vector3(2.6, 0.35, 0.35), top + Vector3(0, 3.6, 0), M.wood(), false)
	# ---- postes de madeira com fiação de um poste ao outro (nunca nos cruzamentos)
	_pole_line(Vector3(MAIN_X + 4.8, 0, -520), Vector3(MAIN_X + 4.8, 0, -718), Vector3(0, 0, -1))
	_pole_line(Vector3(60, 0, -530 - 4.6), Vector3(312, 0, -530 - 4.6), Vector3(1, 0, 0))
	_pole_line(Vector3(60, 0, -640 + 5.0), Vector3(312, 0, -640 + 5.0), Vector3(1, 0, 0))
	if info.has("home"):
		_furnish_home(info.home)
	# ---- pedestres: um laço por quarteirão (pela beira das ruas)
	c.village_loops = []
	for i in XS.size() - 1:
		for j in ZS.size() - 1:
			var xa: float = XS[i] + 4.6
			var xb: float = XS[i + 1] - 4.6
			var za: float = ZS[j] - 4.6
			var zb: float = ZS[j + 1] + 4.6
			var cen := Vector2((xa + xb) * 0.5, (za + zb) * 0.5)
			if cen.distance_to(HILL) < 44.0 or (j == ZS.size() - 2 and (i < 3 or i > 4)):
				continue
			c.village_loops.append(c.walk_loops.size())
			c.walk_loops.append([Vector3(xa, 0.1, za), Vector3(xb, 0.1, za), Vector3(xb, 0.1, zb), Vector3(xa, 0.1, zb)])
	return info

# ---------------------------------------------------------------- peças
var _wall_cols := [Color(0.62, 0.34, 0.25), Color(0.66, 0.38, 0.28), Color(0.85, 0.78, 0.6), Color(0.55, 0.7, 0.62), Color(0.8, 0.62, 0.5),
	Color(0.62, 0.66, 0.78), Color(0.88, 0.85, 0.78), Color(0.76, 0.52, 0.55), Color(0.58, 0.55, 0.5)]
func _mat(col: Color, rough := 0.9) -> Material:
	return M.plain(col, rough)

## barraco: paredes de tijolo (ou reboco desbotado com faixa), porta de madeira, janela com grade,
## telhado de zinco de uma água, caixa d'água azul, às vezes laje inacabada com ferros, varal, cadeira
func _shack(base: Transform3D, w: float, d: float) -> float:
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
	return dx

## Lote 45: casa simples do jogador (barraco mobiliado): cama, mesinha, TV velha, geladeira, fogão,
## caixa d'água e vaga na rua para o carro. Sem sorteio (não muda o mapa)
func _furnish_home(h: Dictionary) -> void:
	var base: Transform3D = h.base
	var w: float = h.w
	var d: float = h.d
	var dx: float = h.dx
	var zb: float = 0.3 + d - 0.2          # parede do fundo (interna)
	var side: float = 1.0 if dx < 0.0 else -1.0       # lado oposto à porta
	var bx: float = side * (w * 0.5 - 1.25)
	# cama de solteiro encostada no fundo
	c._lb(base, Vector3(1.0, 0.4, 2.0), Vector3(bx, 0.35, zb - 1.15), M.wood(), true)
	c._lb(base, Vector3(0.95, 0.16, 1.95), Vector3(bx, 0.63, zb - 1.15), _mat(Color(0.85, 0.84, 0.8), 0.95), false)
	c._lb(base, Vector3(0.96, 0.06, 1.25), Vector3(bx, 0.73, zb - 0.85), _mat(Color(0.25, 0.4, 0.65), 0.95), false)
	c._lb(base, Vector3(0.7, 0.14, 0.4), Vector3(bx, 0.76, zb - 1.9), _mat(Color(0.95, 0.95, 0.92), 0.95), false)
	# geladeira e fogão no outro canto do fundo
	var kx: float = -side * (w * 0.5 - 0.55)
	c._lb(base, Vector3(0.7, 1.7, 0.7), Vector3(kx, 0.95, zb - 0.45), _mat(Color(0.92, 0.92, 0.9), 0.4), true)
	c._lb(base, Vector3(0.6, 0.85, 0.6), Vector3(kx + side * 0.75, 0.5, zb - 0.4), _mat(Color(0.85, 0.85, 0.82), 0.5), true)
	c._lb(base, Vector3(0.62, 0.04, 0.62), Vector3(kx + side * 0.75, 0.95, zb - 0.4), _mat(Color(0.1, 0.1, 0.1), 0.5), false)
	# mesinha com TV de tubo e cadeira de plástico
	var tz: float = zb - 2.9
	c._lb(base, Vector3(0.9, 0.7, 0.5), Vector3(kx + side * 0.2, 0.42, tz), M.wood(), true)
	c._lb(base, Vector3(0.55, 0.45, 0.45), Vector3(kx + side * 0.2, 1.0, tz), _mat(Color(0.18, 0.18, 0.2), 0.6), false)
	c._lb(base, Vector3(0.42, 0.32, 0.02), Vector3(kx + side * 0.2, 1.0, tz + side * 0.0 - 0.24), _mat(Color(0.05, 0.08, 0.1), 0.2), false)
	c._chair(base * Vector3(kx + side * 1.2, 0, tz - 0.9), base.basis.get_euler().y + PI * 0.5 * side, Color(0.92, 0.92, 0.9))
	# tapete
	c._lb(base, Vector3(1.4, 0.02, 1.0), Vector3(0.0, 0.16, zb - 2.6), _mat(Color(0.6, 0.2, 0.18), 1.0), false)
	var st: Array = h.street
	var dirv: Vector3 = (st[1] - st[0]).normalized()
	var car_p: Vector3 = base * Vector3(side * 1.2, 0.7, -3.6 - 1.5)
	info["home_info"] = {"door": base * Vector3(dx, 0.3, -0.9), "bed": base * Vector3(bx - side * 0.8, 0.1, zb - 1.15),
		"spawn": base * Vector3(dx, 0.3, 1.4), "sign": base * Vector3(dx + (1.0 if dx < 0.0 else -1.0) * 1.3, 2.4, 0.08),
		"sign_yaw": base.basis.get_euler().y + PI, "garage": [[car_p, atan2(dirv.x, dirv.z)]]}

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
	occ.append(_foot(base, w * 0.5 + 1.2, -2.0, d + 1.0))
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
	if type != "":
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
	occ.append(_foot(base, w * 0.5 + 1.2, -3.0, d + 1.0))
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
	occ.append(_foot(base, w * 0.5 + 6.5, -2.0, d + 1.0))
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
	occ.append(_foot(base, w * 0.5 + 6.5, -2.0, d + 1.0))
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

## pracinha: chão de cimento rachado, igrejinha no lado oeste (porta para a praça), árvore grande,
## bancos, orelhão, coreto
func _plaza(rc: Rect2) -> void:
	var cen := Vector3(rc.get_center().x, 0, rc.get_center().y)
	c._box(Vector3(rc.size.x, 0.1, rc.size.y), cen + Vector3(0, 0.05, 0), M.concrete(Color(0.42, 0.41, 0.39)), true)
	# igrejinha: corpo de 7 × 11 m inteiro, telhado centrado no corpo (antes ficava pela metade)
	var ib := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(rc.position.x + 2.0, 0.1, cen.z))
	var iw := _mat(Color(0.95, 0.93, 0.86))
	var body := ib * Transform3D(Basis(), Vector3(0, 0, 5.5))       # centro do corpo
	c._lb(body, Vector3(7.0, 4.5, 11.0), Vector3(0, 2.25, 0), iw, true)
	c._roof(body, 7.0, 11.0, 4.5, _mat(Color(0.6, 0.3, 0.2), 0.7), 0.6, iw)
	# torre do sino na frente (porta para a praça = +z local do corpo)
	c._lb(body, Vector3(2.4, 8.2, 2.4), Vector3(0, 4.1, 5.0), iw, true)
	c._roof(body * Transform3D(Basis(), Vector3(0, 0, 5.0)), 2.4, 2.4, 8.2, _mat(Color(0.6, 0.3, 0.2), 0.7), 0.7, iw)
	c._lb(body, Vector3(0.9, 1.0, 0.1), Vector3(0, 6.6, 6.22), _mat(Color(0.15, 0.12, 0.1)), false)
	c._lb(body, Vector3(0.12, 1.4, 0.12), Vector3(0, 10.3, 5.0), _mat(Color(0.3, 0.25, 0.2)), false)
	c._lb(body, Vector3(0.8, 0.12, 0.12), Vector3(0, 10.6, 5.0), _mat(Color(0.3, 0.25, 0.2)), false)
	c._lb(body, Vector3(1.4, 2.4, 0.1), Vector3(0, 1.2, 6.25), M.wood(), false)
	for zz in [-3.0, 0.0, 3.0]:
		for sx in [-1.0, 1.0]:
			c._lb(body, Vector3(0.1, 1.4, 0.8), Vector3(sx * 3.52, 2.4, zz), _mat(Color(0.35, 0.55, 0.85), 0.2), false)
	# árvore, bancos e coreto no resto da praça
	var tc := cen + Vector3(8.0, 0, 0)
	_tree(tc, 1.5)
	for k in 4:
		var a := TAU * k / 4.0 + 0.4
		var p := tc + Vector3(cos(a), 0, sin(a)) * 5.2
		c._boxr(Vector3(1.8, 0.12, 0.5), Transform3D(Basis(Vector3.UP, -a), p + Vector3(0, 0.48, 0)), M.wood(), true)
		c._boxr(Vector3(0.15, 0.45, 0.4), Transform3D(Basis(Vector3.UP, -a), p + Vector3(0, 0.22, 0)), _mat(Color(0.4, 0.4, 0.4)), false)
	var kc := Vector3(rc.end.x - 7.0, 0.1, cen.z)
	c._box(Vector3(6.0, 0.5, 6.0), kc + Vector3(0, 0.25, 0), M.concrete(Color(0.7, 0.7, 0.68)), true)
	for q in 4:
		var qa := TAU * q / 4.0 + PI * 0.25
		c._box(Vector3(0.15, 2.6, 0.15), kc + Vector3(cos(qa) * 2.6, 1.8, sin(qa) * 2.6), _mat(Color(0.95, 0.95, 0.92)), true)
	c._roof(Transform3D(Basis(), kc), 6.4, 6.4, 3.1, _mat(Color(0.25, 0.45, 0.3), 0.7), 0.45)
	# orelhão
	var op := Vector3(rc.end.x - 2.0, 0, rc.end.y - 2.0)
	c._box(Vector3(0.12, 2.0, 0.12), op + Vector3(0, 1.0, 0), _mat(Color(0.3, 0.3, 0.3)), true)
	c._box(Vector3(1.0, 1.0, 1.0), op + Vector3(0, 2.1, 0), _mat(Color(0.95, 0.6, 0.1), 0.5), false)

## ferro-velho: muro de chapa enferrujada, portão para a rua de cima, pilhas de carcaças, pneus,
## sucata, guindaste e container-escritório
func _junkyard(rc: Rect2) -> void:
	var rust := [Color(0.45, 0.25, 0.15), Color(0.5, 0.32, 0.2), Color(0.35, 0.3, 0.28), Color(0.55, 0.4, 0.25)]
	var cen := Vector3(rc.get_center().x, 0, rc.get_center().y)
	c._box(Vector3(rc.size.x, 0.04, rc.size.y), cen + Vector3(0, 0.05, 0), _mat(Color(0.33, 0.3, 0.26), 0.98), false)
	var H := 2.4
	var sheet := M.zinc(Color(0.5, 0.38, 0.28))
	# muro (portão de 6 m na frente, lado norte = rc.end.y)
	c._box(Vector3(rc.size.x, H, 0.12), Vector3(cen.x, H * 0.5, rc.position.y), sheet, true)
	c._box(Vector3(0.12, H, rc.size.y), Vector3(rc.position.x, H * 0.5, cen.z), sheet, true)
	c._box(Vector3(0.12, H, rc.size.y), Vector3(rc.end.x, H * 0.5, cen.z), sheet, true)
	var side := (rc.size.x - 6.0) * 0.5
	c._box(Vector3(side, H, 0.12), Vector3(rc.position.x + side * 0.5, H * 0.5, rc.end.y), sheet, true)
	c._box(Vector3(side, H, 0.12), Vector3(rc.end.x - side * 0.5, H * 0.5, rc.end.y), sheet, true)
	c._sign("FERRO-VELHO", Vector3(cen.x, 3.0, rc.end.y + 0.1), 0.0, Color(1, 0.85, 0.3), 44)
	c._box(Vector3(6.4, 0.25, 0.25), Vector3(cen.x, 2.6, rc.end.y), _mat(Color(0.3, 0.3, 0.3)), false)
	# pilhas de carcaças (caixa de carro + cabine), algumas empilhadas
	for k in 9:
		var p := Vector3(r.randf_range(rc.position.x + 3.0, rc.end.x - 3.0), 0, r.randf_range(rc.position.y + 3.0, rc.end.y - 7.0))
		if Vector2(p.x - (rc.end.x - 4.0), p.z - (rc.position.y + 4.0)).length() < 4.5:
			continue
		var yaw := r.randf() * PI
		var stack := r.randi_range(1, 3)
		for q in stack:
			var col: Color = rust[r.randi() % rust.size()]
			var xf := Transform3D(Basis(Vector3.UP, yaw + r.randf_range(-0.25, 0.25)) * Basis(Vector3.RIGHT, r.randf_range(-0.06, 0.06)), p + Vector3(0, 0.45 + q * 1.15, 0))
			c._boxr(Vector3(1.8, 0.85, 4.0), xf, _mat(col, 0.95), q == 0)
			c._boxr(Vector3(1.6, 0.4, 2.0), xf * Transform3D(Basis(), Vector3(0, 0.6, -0.2)), _mat(col.darkened(0.25), 0.9), false)
			for wx in [-0.85, 0.85]:
				for wz in [-1.3, 1.3]:
					if r.randf() < 0.55:
						c._boxr(Vector3(0.25, 0.6, 0.6), xf * Transform3D(Basis(), Vector3(wx, -0.35, wz)), _mat(Color(0.08, 0.08, 0.08)), false)
	# pneus e sucata
	for k in 7:
		var tp := Vector3(r.randf_range(rc.position.x + 1.5, rc.end.x - 1.5), 0, r.randf_range(rc.position.y + 1.5, rc.position.y + 5.0))
		for q in r.randi_range(2, 5):
			c._box(Vector3(0.75, 0.24, 0.75), tp + Vector3(0, 0.12 + q * 0.25, 0), _mat(Color(0.07, 0.07, 0.07), 0.9), q == 0)
	for k in 6:
		var sp := Vector3(r.randf_range(rc.position.x + 2.0, rc.end.x - 2.0), 0, r.randf_range(rc.position.y + 2.0, rc.end.y - 6.0))
		for q in 5:
			c._boxr(Vector3(r.randf_range(0.3, 1.4), r.randf_range(0.1, 0.5), r.randf_range(0.3, 1.2)), Transform3D(Basis(Vector3.UP, r.randf() * PI) * Basis(Vector3.RIGHT, r.randf_range(-0.4, 0.4)), sp + Vector3(r.randf_range(-0.8, 0.8), 0.2 + q * 0.15, r.randf_range(-0.8, 0.8))), _mat(rust[r.randi() % rust.size()]), false)
	# guindaste amarelo (coluna, braço, cabo e ímã)
	var gp := Vector3(rc.end.x - 4.0, 0, rc.position.y + 4.0)
	c._box(Vector3(1.6, 1.0, 1.6), gp + Vector3(0, 0.5, 0), _mat(Color(0.3, 0.3, 0.3)), true)
	c._box(Vector3(0.6, 7.0, 0.6), gp + Vector3(0, 4.5, 0), _mat(Color(0.9, 0.7, 0.1), 0.6), true)
	c._boxr(Vector3(0.4, 0.4, 9.0), Transform3D(Basis(Vector3.UP, -0.6) * Basis(Vector3.RIGHT, -0.25), gp + Vector3(-2.3, 8.8, 3.4)), _mat(Color(0.9, 0.7, 0.1), 0.6), false)
	c._box(Vector3(0.04, 4.0, 0.04), gp + Vector3(-4.2, 7.6, 6.5), _mat(Color(0.1, 0.1, 0.1)), false)
	c._box(Vector3(1.4, 0.3, 1.4), gp + Vector3(-4.2, 5.5, 6.5), _mat(Color(0.2, 0.2, 0.22)), false)
	# container-escritório
	var op := Vector3(rc.position.x + 4.0, 0, rc.end.y - 3.5)
	c._box(Vector3(6.0, 2.6, 2.4), op + Vector3(0, 1.3, 0), _mat(Color(0.2, 0.42, 0.55), 0.7), true)
	c._box(Vector3(0.9, 2.0, 0.05), op + Vector3(1.6, 1.0, 1.22), M.wood(), false)
	_minimap(Transform3D(Basis(), Vector3(cen.x, 0, rc.position.y)), rc.size.x, rc.size.y)

## estacionamento de terra com vagas pintadas a cal (os carros velhos ficam aqui)
func _parking(rc: Rect2) -> void:
	var cen := Vector3(rc.get_center().x, 0, rc.get_center().y)
	c._box(Vector3(rc.size.x, 0.04, rc.size.y), cen + Vector3(0, 0.055, 0), _mat(Color(0.5, 0.42, 0.32), 0.97), false)
	for k in 6:
		var x: float = rc.position.x + 1.0 + k * 8.0
		if x > rc.end.x - 0.5:
			break
		c._box(Vector3(0.12, 0.02, 5.0), Vector3(x, 0.08, cen.z + 2.0), _mat(Color(0.9, 0.9, 0.85)), false)
	# mureta baixa nos fundos e placa
	c._box(Vector3(rc.size.x, 0.6, 0.25), Vector3(cen.x, 0.3, rc.position.y + 0.2), _mat(Color(0.6, 0.6, 0.58)), true)
	c._sign("ESTACIONAMENTO", Vector3(rc.position.x + 2.0, 2.2, rc.end.y - 0.5), 0.0, Color(1, 1, 0.9), 34)
	c._box(Vector3(0.1, 2.0, 0.1), Vector3(rc.position.x + 2.0, 1.0, rc.end.y - 0.55), M.wood(), false)

## horta com canteiros e cerquinha
func _garden(p: Vector3) -> void:
	for k in 3:
		c._box(Vector3(3.6, 0.2, 0.8), p + Vector3(0, 0.1, -1.1 + k * 1.1), _mat(Color(0.38, 0.27, 0.17), 0.98), false)
		for q in 5:
			c._box(Vector3(0.35, 0.35, 0.35), p + Vector3(-1.4 + q * 0.7, 0.35, -1.1 + k * 1.1), _mat(Color(0.25, 0.55, 0.2).lerp(Color(0.5, 0.6, 0.2), r.randf())), false)
	for q in 8:
		c._box(Vector3(0.08, 0.7, 0.08), p + Vector3(-1.9 + q * 0.54, 0.35, -1.8), M.wood(), false)

## puxadinho / depósito de tábuas com telhado de zinco
func _shed(p: Vector3) -> void:
	var yaw := r.randf() * TAU
	var b := Transform3D(Basis(Vector3.UP, yaw), p)
	var col: Color = _wall_cols[r.randi() % _wall_cols.size()]
	c._lb(b, Vector3(3.4, 2.2, 2.6), Vector3(0, 1.1, 0), M.plaster(col) if r.randf() < 0.5 else M.wood(), true)
	c._boxr(Vector3(3.9, 0.06, 3.1), b * Transform3D(Basis(Vector3.RIGHT, 0.18), Vector3(0, 2.35, 0)), M.zinc(Color(0.5, 0.48, 0.45)), false)
	c._lb(b, Vector3(0.9, 1.9, 0.05), Vector3(0.6, 0.95, -1.32), M.wood(), false)
	_minimap(b * Transform3D(Basis(), Vector3(0, 0, -1.3)), 3.4, 2.6)

## entulho: tijolos, telhas quebradas, saco de cimento, carrinho de mão
func _rubble(p: Vector3) -> void:
	for k in 7:
		c._boxr(Vector3(r.randf_range(0.3, 1.1), r.randf_range(0.15, 0.6), r.randf_range(0.3, 1.0)), Transform3D(Basis(Vector3.UP, r.randf() * PI) * Basis(Vector3.RIGHT, r.randf_range(-0.3, 0.3)), p + Vector3(r.randf_range(-1.6, 1.6), 0.18, r.randf_range(-1.2, 1.2))), _mat([Color(0.6, 0.35, 0.25), Color(0.6, 0.6, 0.58), Color(0.5, 0.45, 0.38)][r.randi() % 3]), false)
	if r.randf() < 0.5:
		var wb := Transform3D(Basis(Vector3.UP, r.randf() * TAU), p + Vector3(1.2, 0, 0.8))
		c._lb(wb, Vector3(0.7, 0.35, 1.0), Vector3(0, 0.55, 0), _mat(Color(0.2, 0.45, 0.25), 0.6), false)
		c._lb(wb, Vector3(0.12, 0.4, 0.4), Vector3(0, 0.2, 0.55), _mat(Color(0.08, 0.08, 0.08)), false)

## galinheiro de tela com casinha
func _coop(p: Vector3) -> void:
	var b := Transform3D(Basis(Vector3.UP, r.randf() * TAU), p)
	c._lb(b, Vector3(1.6, 1.2, 1.2), Vector3(-1.2, 0.6, 0), M.wood(), true)
	c._boxr(Vector3(1.9, 0.06, 1.5), b * Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(-1.2, 1.3, 0)), M.zinc(Color(0.55, 0.4, 0.3)), false)
	for q in 6:
		var qa := TAU * q / 6.0
		c._lb(b, Vector3(0.06, 1.1, 0.06), Vector3(0.6 + cos(qa) * 1.3, 0.55, sin(qa) * 1.3), M.wood(), false)
	for q in 4:
		c._lb(b, Vector3(0.3, 0.3, 0.4), Vector3(r.randf_range(-0.2, 1.4), 0.15, r.randf_range(-0.8, 0.8)), _mat(Color(0.95, 0.92, 0.85) if r.randf() < 0.6 else Color(0.55, 0.3, 0.15)), false)

func _tree(p: Vector3, s := 1.0) -> void:
	var th := r.randf_range(2.2, 3.2) * s
	c._box(Vector3(0.4, th, 0.4) * Vector3(s, 1, s), p + Vector3(0, th * 0.5, 0), _mat(Color(0.35, 0.24, 0.15)), true)
	var g: Color = [Color(0.2, 0.42, 0.18), Color(0.26, 0.48, 0.2), Color(0.3, 0.45, 0.16)][r.randi() % 3]
	c._boxr(Vector3(3.2, 2.0, 3.2) * s, Transform3D(Basis(Vector3.UP, r.randf() * PI), p + Vector3(0, th + 0.8 * s, 0)), _mat(g), false)
	c._boxr(Vector3(2.2, 1.4, 2.2) * s, Transform3D(Basis(Vector3.UP, r.randf() * PI), p + Vector3(0, th + 2.0 * s, 0)), _mat(g.lightened(0.08)), false)

## linha de postes de madeira: um poste a cada ~22 m (fora dos cruzamentos) e os fios vão de um
## poste ao seguinte, com barriga (antes cada poste tinha um fio de 14 m solto no ar)
func _pole_line(a: Vector3, b: Vector3, dirv: Vector3) -> void:
	var poles: Array = []
	var L := a.distance_to(b)
	var t := 0.0
	while t <= L:
		var p := a + (b - a).normalized() * t
		var bad := false
		for x in XS:
			if absf(p.x - x) < 11.0 and dirv.x != 0.0:
				bad = true
		for z in ZS:
			if absf(p.z - z) < 11.0 and dirv.z != 0.0:
				bad = true
		for o in occ:
			if (o as Rect2).grow(-0.5).has_point(Vector2(p.x, p.z)) and not _is_road(o):
				bad = true
		if bad:
			t += 2.0
			continue
		poles.append(p)
		t += 22.0
	var wood := _mat(Color(0.38, 0.28, 0.18))
	var wire := _mat(Color(0.06, 0.06, 0.06))
	var side := Vector3(-dirv.z, 0, dirv.x)
	for i in poles.size():
		var p: Vector3 = poles[i]
		c._box(Vector3(0.22, 7.5, 0.22), p + Vector3(0, 3.75, 0), wood, true)
		c._boxr(Vector3(1.6, 0.12, 0.12), Transform3D(Basis(Vector3.UP, atan2(side.x, side.z) + PI * 0.5), p + Vector3(0, 7.0, 0)), wood, false)
		if i == 0:
			continue
		var q: Vector3 = poles[i - 1]
		for sx in [-0.6, 0.6]:
			var p0: Vector3 = q + side * sx + Vector3(0, 6.9, 0)
			var p1: Vector3 = p + side * sx + Vector3(0, 6.9, 0)
			var mid: Vector3 = (p0 + p1) * 0.5 - Vector3(0, 0.45, 0)
			for seg in [[p0, mid], [mid, p1]]:
				var d: Vector3 = seg[1] - seg[0]
				var xf := Transform3D(Basis.looking_at(d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT), (seg[0] + seg[1]) * 0.5)
				c._boxr(Vector3(0.03, 0.03, d.length()), xf, wire, false)

var _road_rects: Array = []
func _is_road(o: Rect2) -> bool:
	return _road_rects.has(o)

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
		if da > -3.1 and da < 0.12:
			continue          # abertura por onde a escada chega: a cabeça (1,9 m) passa por baixo do piso da galeria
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
