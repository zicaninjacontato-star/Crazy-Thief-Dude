## Centro de Lazer (Lote 35): boliche com 4 pistas e campinho de pênalti e as máquinas de fliperama
## dentro da conveniência do posto. Lote 46: boliche e pênalti ficam no 2º andar do Shopping (mall.gd):
## tudo é deslocado por OFF (o piso de cima fica a +6,2 m) e o boliche ficou mais estreito. Só constrói (nada de sorteio: o mapa não muda); a lógica dos jogos fica
## em minigames.gd. Devolve o dicionário city.leisure.
extends RefCounted

const M := preload("res://scripts/mats.gd")

var c        # city
const BOWL_X := -41.0
const BOWL_Z0 := -242.0          # parede da frente (porta)
const BOWL_Z1 := -274.0          # parede do fundo
const BOWL_HW := 11.0            # meia largura do salão (Lote 46: era 19)
## Lote 46: deslocamento do boliche e do pênalti até o 2º andar do Shopping
const OFF_BOWL := Vector3(-5.0, 6.2, -30.0)       # BOWL_X −46, porta em z −272, piso em 6,4
const OFF_PEN := Vector3(-18.0, 6.2, -1.0)        # gol em (−21, −301)
var OFF := Vector3.ZERO
const LANE_DX := [-3.15, -1.05, 1.05, 3.15]
const FOUL_Z := -250.0
const PIN_Z := -266.0
const LANE_TOP := 0.32
const PEN_X := -3.0
const PEN_GOAL_Z := -300.0

func build(city) -> Dictionary:
	c = city
	var out := {}
	OFF = OFF_BOWL
	out["bowl"] = _bowling()
	OFF = OFF_PEN
	out["pen"] = _penalty()
	OFF = Vector3.ZERO
	out["arcade"] = _arcade()
	return out

func _label(t: String, p: Vector3, yaw: float, col: Color, size := 64, px := 0.01) -> void:
	var l := Label3D.new()
	l.text = t
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 10
	l.shaded = false
	l.double_sided = false
	l.rotation.y = yaw
	l.position = p + OFF
	c.add_child(l)

func _b(size: Vector3, pos: Vector3, mat: Material, col: bool) -> void:
	c._box(size, pos + OFF, mat, col)

# ---------------------------------------------------------------- boliche
func _bowling() -> Dictionary:
	var x0 := BOWL_X - BOWL_HW
	var x1 := BOWL_X + BOWL_HW
	var z0 := BOWL_Z0
	var z1 := BOWL_Z1
	var wall := M.plain(Color(0.22, 0.2, 0.32), 0.7)
	var ext := M.plain(Color(0.16, 0.14, 0.26), 0.6)
	var wood := M.plain(Color(0.86, 0.68, 0.42), 0.25)
	var dark := M.plain(Color(0.06, 0.06, 0.08), 0.8)
	var H := 6.0
	var cz := (z0 + z1) * 0.5
	# piso, teto e paredes (porta larga na frente, virada para a rua z = −224)
	_b(Vector3(x1 - x0, 0.06, z0 - z1), Vector3(BOWL_X, 0.17, cz), M.plain(Color(0.18, 0.16, 0.24), 0.6), false)
	_b(Vector3(x1 - x0 + 0.6, 0.4, z0 - z1 + 0.6), Vector3(BOWL_X, H + 0.2, cz), ext, true)
	_b(Vector3(0.3, H, z0 - z1), Vector3(x0, H * 0.5, cz), ext, true)
	_b(Vector3(0.3, H, z0 - z1), Vector3(x1, H * 0.5, cz), ext, true)
	_b(Vector3(x1 - x0, H, 0.3), Vector3(BOWL_X, H * 0.5, z1), ext, true)
	var door_w := 5.0
	var side_w := (x1 - x0 - door_w) * 0.5
	_b(Vector3(side_w, H, 0.3), Vector3(x0 + side_w * 0.5, H * 0.5, z0), ext, true)
	_b(Vector3(side_w, H, 0.3), Vector3(x1 - side_w * 0.5, H * 0.5, z0), ext, true)
	_b(Vector3(door_w, H - 3.2, 0.3), Vector3(BOWL_X, 3.2 + (H - 3.2) * 0.5, z0), ext, true)
	# fachada: letreiro de neon e pinos gigantes de enfeite
	_label("BOLICHE STRIKE", Vector3(BOWL_X, 4.6, z0 + 0.25), 0.0, Color(1.0, 0.35, 0.8), 150, 0.012)
	for sx in [-1.0, 1.0]:
		var pp := Vector3(BOWL_X + sx * 5.0, 0.2, z0 + 1.0)
		_b(Vector3(0.7, 2.2, 0.7), pp + Vector3(0, 1.1, 0), M.plain(Color(0.96, 0.96, 0.95), 0.4), true)
		_b(Vector3(0.74, 0.25, 0.74), pp + Vector3(0, 1.7, 0), M.plain(Color(0.85, 0.1, 0.1), 0.4), false)
		_b(Vector3(0.5, 0.5, 0.5), pp + Vector3(0, 2.45, 0), M.plain(Color(0.96, 0.96, 0.95), 0.4), false)
	# paredes internas e luzes do teto
	_b(Vector3(x1 - x0 - 0.8, 0.12, 0.4), Vector3(BOWL_X, H - 0.2, z0 - 8.0), M.emissive(Color(0.9, 0.4, 1.0), 2.0), false)
	for k in 5:
		_b(Vector3(14.0, 0.06, 0.4), Vector3(BOWL_X, H - 0.06, FOUL_Z - 2.0 - k * 4.0), M.emissive(Color(1.0, 0.96, 0.9), 2.4), false)
	# pistas: madeira lisa, canaletas, divisórias, fundo preto (onde os pinos caem)
	var lanes := []
	for i in LANE_DX.size():
		var lx: float = BOWL_X + LANE_DX[i]
		var L := (FOUL_Z + 0.4) - (PIN_Z - 2.6)
		var lzc := ((FOUL_Z + 0.4) + (PIN_Z - 2.6)) * 0.5
		_b(Vector3(1.06, LANE_TOP - 0.2, L), Vector3(lx, 0.2 + (LANE_TOP - 0.2) * 0.5, lzc), wood, true)
		# setas de mira e linha de falta
		_b(Vector3(1.06, 0.01, 0.05), Vector3(lx, LANE_TOP + 0.005, FOUL_Z), M.plain(Color(0.1, 0.1, 0.12), 0.6), false)
		for a in 5:
			_b(Vector3(0.06, 0.01, 0.22), Vector3(lx + (a - 2) * 0.18, LANE_TOP + 0.005, FOUL_Z - 4.5 - absf(a - 2) * 0.3), M.plain(Color(0.25, 0.12, 0.05), 0.6), false)
		for sx in [-1.0, 1.0]:
			# canaleta (mais baixa: a bola que cai nela passa reto pelos pinos)
			_b(Vector3(0.24, 0.04, L), Vector3(lx + sx * 0.65, 0.22, lzc), M.plain(Color(0.35, 0.35, 0.38), 0.3, 0.5), true)
			_b(Vector3(0.04, 0.22, L), Vector3(lx + sx * 0.79, 0.31, lzc), M.plain(Color(0.3, 0.3, 0.34), 0.4), true)
		# fundo: poço e cortina preta
		_b(Vector3(1.9, 0.02, 1.4), Vector3(lx, 0.06, PIN_Z - 3.3), dark, false)
		_b(Vector3(2.0, 1.2, 0.2), Vector3(lx, 1.1, PIN_Z - 4.3), dark, true)
		_b(Vector3(2.0, 0.5, 2.0), Vector3(lx, 2.3, PIN_Z - 2.0), M.plain(Color(0.12, 0.12, 0.16), 0.6), false)
		# telão de pontos em cima da pista e número
		_b(Vector3(1.7, 0.9, 0.1), Vector3(lx, 4.4, FOUL_Z - 1.5), M.emissive(Color(0.15, 0.3, 0.8), 1.4), false)
		_label("PISTA %d" % (i + 1), Vector3(lx, 4.4, FOUL_Z - 1.43), 0.0, Color(1, 1, 1), 56, 0.008)
		lanes.append({"x": lx + OFF.x, "start": Vector3(lx, 0.3, FOUL_Z + 2.2) + OFF, "foul": Vector3(lx, LANE_TOP, FOUL_Z) + OFF, "pins": Vector3(lx, LANE_TOP, PIN_Z) + OFF})
	# divisórias entre as pistas (retorno da bola)
	for i in LANE_DX.size() + 1:
		var dx: float = -4.2 + i * 2.1
		var L2 := (FOUL_Z + 0.4) - (PIN_Z - 2.6)
		_b(Vector3(0.26, 0.26, L2), Vector3(BOWL_X + dx, 0.33, ((FOUL_Z + 0.4) + (PIN_Z - 2.6)) * 0.5), M.plain(Color(0.2, 0.2, 0.26), 0.5), true)
		if i > 0 and i < LANE_DX.size():
			# retorno de bolas no meio de cada par
			_b(Vector3(0.6, 0.7, 1.4), Vector3(BOWL_X + dx, 0.55, FOUL_Z + 3.2), M.plain(Color(0.15, 0.15, 0.2), 0.4), true)
			for b in 3:
				_b(Vector3(0.2, 0.2, 0.2), Vector3(BOWL_X + dx, 0.98, FOUL_Z + 2.7 + b * 0.4), M.plain(Color.from_hsv(float(b + i) / 6.0, 0.7, 0.8), 0.2), false)
	# área de espera: sofás e mesinhas atrás das pistas
	# (Lote 46) encostados na parede da frente, dos dois lados da porta: antes ficavam atrás da linha de
	# lançamento e tapavam a câmera do jogo
	for sx in [-3.4, 3.4, -5.4, 5.4]:
		var lx: float = BOWL_X + sx
		_b(Vector3(1.6, 0.45, 0.7), Vector3(lx, 0.42, z0 - 1.0), M.plain(Color(0.55, 0.12, 0.45), 0.7), true)
		_b(Vector3(1.6, 0.8, 0.2), Vector3(lx, 0.8, z0 - 0.6), M.plain(Color(0.55, 0.12, 0.45), 0.7), false)
	# balcão e lanchonete à esquerda, máquinas de prêmio à direita
	_b(Vector3(1.0, 1.1, 8.0), Vector3(x0 + 3.0, 0.75, z0 - 6.0), M.plain(Color(0.3, 0.12, 0.35), 0.5), true)
	_b(Vector3(1.2, 0.08, 8.2), Vector3(x0 + 3.0, 1.33, z0 - 6.0), M.plain(Color(0.9, 0.9, 0.92), 0.2), false)
	for k in 6:
		_b(Vector3(0.5, 0.35, 0.5), Vector3(x0 + 1.0, 1.6 + (k % 2) * 0.45, z0 - 3.5 - (k / 2) * 1.6), M.plain(Color.from_hsv(float(k) / 6.0, 0.7, 0.9), 0.3), false)
	_label("LANCHES · SAPATOS", Vector3(x0 + 0.3, 3.2, z0 - 6.0), PI * 0.5, Color(1.0, 0.8, 0.3), 60, 0.009)
	for k in 3:
		var mp := Vector3(x1 - 1.2, 0.2, z0 - 3.0 - k * 2.0)
		_b(Vector3(1.0, 1.9, 1.0), mp + Vector3(0, 0.95, 0), M.plain(Color.from_hsv(0.55 + k * 0.12, 0.7, 0.6), 0.4), true)
		_b(Vector3(0.05, 0.6, 0.7), mp + Vector3(-0.53, 1.3, 0), M.emissive(Color.from_hsv(0.55 + k * 0.12, 0.6, 1.0), 1.6), false)
	return {"lanes": lanes, "door": Vector3(BOWL_X, 0.3, z0 + 1.5) + OFF, "x0": x0 + OFF.x, "x1": x1 + OFF.x, "z0": z0 + OFF.z, "z1": z1 + OFF.z}

# ---------------------------------------------------------------- campinho de pênalti
func _penalty() -> Dictionary:
	var gx := PEN_X
	var gz := PEN_GOAL_Z
	# (Lote 38) campo menor: 19 × 24 m (antes 28 × 52)
	var fx0 := gx - 9.5
	var fx1 := gx + 9.5
	var fz0 := gz + 24.0
	var fz1 := gz - 3.0
	var white := M.plain(Color(0.95, 0.95, 0.95), 0.6)
	_b(Vector3(fx1 - fx0, 0.04, fz0 - fz1), Vector3(gx, 0.2, (fz0 + fz1) * 0.5), M.plain(Color(0.2, 0.55, 0.2), 0.9), false)
	# linhas
	_b(Vector3(fx1 - fx0, 0.01, 0.12), Vector3(gx, 0.225, gz), white, false)
	_b(Vector3(fx1 - fx0, 0.01, 0.12), Vector3(gx, 0.225, fz0 + 1.0), white, false)
	for sx in [-1.0, 1.0]:
		_b(Vector3(0.12, 0.01, fz0 - fz1 - 1.0), Vector3(gx + sx * 9.0, 0.225, (fz0 + fz1) * 0.5 + 0.5), white, false)
		_b(Vector3(0.12, 0.01, 14.0), Vector3(gx + sx * 7.0, 0.225, gz + 7.0), white, false)
		_b(Vector3(0.12, 0.01, 5.0), Vector3(gx + sx * 4.5, 0.225, gz + 2.5), white, false)
	_b(Vector3(14.0, 0.01, 0.12), Vector3(gx, 0.225, gz + 14.0), white, false)
	_b(Vector3(9.0, 0.01, 0.12), Vector3(gx, 0.225, gz + 5.0), white, false)
	_b(Vector3(0.3, 0.01, 0.3), Vector3(gx, 0.226, gz + 11.0), white, false)      # marca do pênalti
	# gol: traves, travessão e rede
	var W := 3.0
	var Hh := 2.2
	var post := M.plain(Color(0.97, 0.97, 0.97), 0.3)
	for sx in [-1.0, 1.0]:
		_b(Vector3(0.12, Hh, 0.12), Vector3(gx + sx * W, 0.2 + Hh * 0.5, gz), post, true)
		_b(Vector3(0.06, 0.06, 1.6), Vector3(gx + sx * W, 0.2 + Hh, gz - 0.8), post, false)
	_b(Vector3(W * 2.0 + 0.12, 0.12, 0.12), Vector3(gx, 0.2 + Hh, gz), post, true)
	var net := M.plain(Color(0.95, 0.95, 0.95), 0.9)
	net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net.albedo_color = Color(0.95, 0.95, 0.95, 0.35)
	_b(Vector3(W * 2.0, Hh, 0.04), Vector3(gx, 0.2 + Hh * 0.5, gz - 1.6), net, true)
	for sx in [-1.0, 1.0]:
		_b(Vector3(0.04, Hh, 1.6), Vector3(gx + sx * W, 0.2 + Hh * 0.5, gz - 0.8), net, false)
	_b(Vector3(W * 2.0, 0.04, 1.6), Vector3(gx, 0.2 + Hh, gz - 0.8), net, false)
	# alambrado baixo e arquibancada de lado
	for sx in [-1.0, 1.0]:
		_b(Vector3(0.08, 1.2, fz0 - fz1 + 2.0), Vector3(gx + sx * 9.6, 0.8, (fz0 + fz1) * 0.5), M.plain(Color(0.3, 0.32, 0.34), 0.4, 0.6), true)
	_b(Vector3(19.2, 1.2, 0.08), Vector3(gx, 0.8, fz1 - 1.0), M.plain(Color(0.3, 0.32, 0.34), 0.4, 0.6), true)
	for r in 3:
		_b(Vector3(1.0, 0.4 + r * 0.45, 12.0), Vector3(gx + 10.8 + r * 1.0, 0.4 + r * 0.22, (fz0 + fz1) * 0.5), M.plain(Color(0.2, 0.35, 0.7), 0.6), true)
	_label("PÊNALTI · $10", Vector3(gx, 3.6, gz - 0.1), 0.0, Color(1.0, 0.95, 0.3), 90, 0.012)
	return {"spot": Vector3(gx, 0.3, gz + 11.0) + OFF, "goal": Vector3(gx, 0.3, gz) + OFF, "w": W, "h": Hh, "base": 0.2 + OFF.y}

# ---------------------------------------------------------------- fliperama na conveniência do posto
func _arcade() -> Array:
	var gi: Dictionary = c._store_info.get("gas", {})
	if gi.is_empty():
		return []
	var out := []
	var names := [["METEOROS", Color(0.3, 0.8, 1.0), "meteor"], ["CORRIDA RETRÔ", Color(1.0, 0.45, 0.2), "race"]]
	for k in names.size():
		var p := Vector3(float(gi.x0) + 0.6, 0.27, float(gi.z0) + 2.4 + k * 2.1)
		var col: Color = names[k][1]
		c._box(Vector3(0.75, 1.75, 0.85), p + Vector3(0, 0.875, 0), M.plain(Color(0.08, 0.08, 0.12), 0.5), true)
		c._box(Vector3(0.04, 0.6, 0.62), p + Vector3(0.39, 1.25, 0), M.emissive(col, 1.3), false)
		c._box(Vector3(0.3, 0.06, 0.7), p + Vector3(0.45, 0.95, 0), M.plain(Color(0.15, 0.15, 0.2), 0.4), false)
		c._box(Vector3(0.1, 0.2, 0.75), p + Vector3(0.35, 1.72, 0), M.emissive(col.lightened(0.2), 1.8), false)
		_label(names[k][0], p + Vector3(0.42, 1.72, 0), PI * 0.5, Color(1, 1, 1), 40, 0.006)
		out.append({"pos": p + Vector3(1.25, 0, 0), "cab": p, "game": names[k][2], "name": names[k][0], "yaw": -PI * 0.5})
	return out
