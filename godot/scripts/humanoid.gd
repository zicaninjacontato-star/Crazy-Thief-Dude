extends Node3D
static var prof_on := false
static var prof_us := 0
## Corpo humano (provisório até termos um modelo com esqueleto): 10 ossos, cada um uma malha só
## (todas as partes do osso fundidas, 1 material com cor por vértice → poucas draw calls).
## Animação procedural de andar/correr/sentar e ragdoll físico de verdade (RigidBody3D + juntas).

const M := preload("res://scripts/mats.gd")
const MCPU := preload("res://scripts/meshcpu.gd")
const FXW := preload("res://scripts/fx.gd")

static var _mat: StandardMaterial3D

var phase := 0.0
var sitting := false
var skinned := false     # corpo com malha contínua + Skeleton3D (item 1 do plano)
## etapa 1b: todos (pedestres, polícia, gangues, motoristas) usam o corpo novo; false = cápsulas antigas (comparar FPS)
static var SKIN_ALL: bool = OS.get_environment("NOSKIN") == ""
var _skel: Skeleton3D
var _skin_mi: MeshInstance3D
var _bidx := {}
var _torn := ""
var bones := {}          # nome -> Node3D (pivô)
var spec := {}           # nome -> {len, rad, parent, mass}
var skin_c := Color.WHITE
var ragdolled := false
var parts: Array = []    # RigidBody3D do ragdoll
var aiming := false
var punch_t := 0.0
var punch_kind := 0      # 0 direto direita, 1 direto esquerda, 2 chute
var swimming := false
var crawling := false      # ferido na perna: deitado de bruços, se arrastando com os braços
var moto_pose := false
var pedal := -1.0        # bicicleta: fase do pedal (<0 = não pedala)
var guard := false       # guarda alta (modo luta)
var hide_gun := false     # celular na mão (câmera do celular): arma guardada
var dodge_t := 0.0       # esquiva (jogador): agacha e inclina para o lado do pulo
var dodge_side := 1.0
var arm_pose := ""       # só os braços: "handsup" (rendido), "phone" (ligando para a polícia)
var hurt_t := 0.0        # reação a um soco (cabeça e tronco jogados para trás)
var hurt_side := 1.0
var rag_alive := false   # o próximo ragdoll é só uma derrubada (vai levantar): músculos mais firmes
var chute_pull := 0.0    # paraquedas: >0 puxa o freio esquerdo, <0 o direito
var limp := 0.0          # 0..1: mancando (tiro na perna)
var arm_hurt := 0.0      # >0: segurando o braço ferido
var throw_t := 0.0
var dive := false
var crouching := false
var slumped := false
var _seed_ph := randf() * TAU   # fase própria (cada um dança/gesticula num ritmo)
var airborne := false      # jogador no ar (pulo/queda)
var air_vy := 0.0
var _air_t := 0.0
var pose := ""            # vault, climb, carry, drag, tackle, pull, break, lockpick, cover, carried
var pose_t := 0.0
var gun_kind := ""
var aim_pitch := 0.0
var reload_t := 0.0
var reload_dur := 1.0
var gun: Node3D

## arma na mão direita (apontando para frente quando o braço está esticado)
## ponta do cano da arma na mão (o tiro sai daqui); fallback = peito
func muzzle_pos(fallback: Vector3) -> Vector3:
	if gun == null or not is_instance_valid(gun) or not gun.visible or gun_kind in ["", "fist", "grenade", "molotov"]:
		return fallback
	var L: float = {"pistol": 0.22, "smg": 0.42, "rifle": 0.85, "sniper": 0.85, "shotgun": 0.75, "rpg": 0.65}.get(gun_kind, 0.3)
	var tip: Vector3 = gun.global_transform * Vector3(0, -L + 0.04, 0.03)
	return tip if tip.distance_to(fallback) < 1.6 else fallback

func give_gun(g: Node3D) -> void:
	if gun:
		gun.queue_free()
	gun = g
	bones.foreR.add_child(g)
	g.position = Vector3(0, -0.33, 0.02)

static func material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.78
	return _mat

## ex (opcional): jacket (Color, alfa 0 = sem), hat (0 nenhum, 1 boné, 2 touca), hat_c (Color), glasses (bool)
var _pc := [Color.WHITE, Color.GRAY, Color.WHITE]
var build_args: Array = []    # Lote 47: cores/roupa usadas (quem vira hostil mantém a mesma aparência)
func build(shirt: Color, pants: Color, skin: Color, hair: Color, ex := {}) -> void:
	build_args = [shirt, pants, skin, hair, ex.duplicate()]
	if SKIN_ALL:
		skinned = true
	skin_c = skin
	# roupas de trabalho: trocam cores/peças antes de montar o corpo
	var work: String = str(ex.get("work", ""))
	if work != "":
		ex = ex.duplicate()
		match work:
			"doctor":
				shirt = Color(0.55, 0.72, 0.85)
				pants = Color(0.92, 0.93, 0.95)
				ex["jacket"] = Color(0.96, 0.97, 0.98)
				ex["jk"] = 0
				ex["shoes"] = 3
				ex["shoe_c"] = Color(0.9, 0.9, 0.92)
			"nurse":
				shirt = Color(0.45, 0.68, 0.78)
				pants = shirt
				ex["shoes"] = 0
				ex["shoe_c"] = Color(0.93, 0.93, 0.95)
			"gari":
				shirt = Color(0.95, 0.45, 0.08)
				pants = Color(0.9, 0.42, 0.08)
				ex["hat"] = 1
				ex["hat_c"] = Color(0.95, 0.45, 0.08)
				ex["shoes"] = 1
				ex["shoe_c"] = Color(0.12, 0.12, 0.13)
			"police":
				shirt = Color(0.1, 0.17, 0.36)
				pants = Color(0.07, 0.1, 0.22)
				ex["hat"] = 1
				ex["hat_c"] = Color(0.06, 0.09, 0.2)
				ex["shoes"] = 1
				ex["top"] = 4
			"guard":
				shirt = Color(0.08, 0.09, 0.11)
				pants = Color(0.07, 0.07, 0.09)
				ex["hat"] = 1
				ex["hat_c"] = Color(0.06, 0.06, 0.08)
				ex["shoes"] = 1
			"worker":
				shirt = Color(0.3, 0.38, 0.55)
				pants = Color(0.25, 0.28, 0.33)
				ex["jacket"] = Color(0.85, 0.95, 0.15)
				ex["jk"] = 1
				ex["hat"] = 5
				ex["hat_c"] = Color(0.98, 0.82, 0.1)
				ex["shoes"] = 1
				ex["shoe_c"] = Color(0.35, 0.22, 0.12)
	_pc = [shirt if not ex.get("beach", false) else skin, pants, skin]
	var shoe: Color = ex.get("shoe_c", Color(0.07, 0.07, 0.08))
	var body_t: int = int(ex.get("body", 0))      # 0 homem · 1 mulher · 2 homem forte · 3 magro · 4 mulher forte
	var hair_st: int = int(ex.get("hair_style", 0))   # 0 curto · 1 comprido · 2 coque · 3 careca · 4 rabo de cavalo
	stoop = 0.32 if ex.get("old", false) else 0.0
	var shoes: int = int(ex.get("shoes", 0))        # 0 tênis · 1 bota · 2 chinelo · 3 sapato
	var top: int = int(ex.get("top", 0))            # 0 camiseta · 1 regata · 2 blusa · 3 moletom · 4 polo
	var shorts: bool = int(ex.get("legs", 0)) == 1
	var shin_c := pants
	var dive: bool = ex.get("dive", false)
	if ex.get("beach", false):
		# praia: sem camiseta, de short e descalço
		shirt = skin
		shin_c = skin
		shoe = skin.darkened(0.1)
		shoes = 2
		top = 1
		# mulheres: biquíni (sutiã + calcinha na mesma cor; a cor do "short" vira a do biquíni)
		if body_t == 1 or body_t == 4:
			shirt = pants
	elif dive:
		# roupa de mergulho: macacão de neoprene escuro com faixas e nadadeiras
		shirt = Color(0.05, 0.07, 0.12)
		pants = shirt
		shin_c = shirt
		shoe = Color(0.02, 0.02, 0.03)
		top = 2
		shorts = false
	elif shorts:
		shin_c = skin
	# ossos (pivôs)
	_bone("hips", null, Vector3(0, 0.98, 0))
	_bone("chest", "hips", Vector3(0, 0.08, 0))
	_bone("head", "chest", Vector3(0, 0.6, 0))
	for s in [-1.0, 1.0]:
		var sd := "L" if s < 0 else "R"
		_bone("thigh" + sd, "hips", Vector3(0.1 * s, 0.0, 0))
		_bone("shin" + sd, "thigh" + sd, Vector3(0, -0.47, 0))
		_bone("upper" + sd, "chest", Vector3(0.22 * s, 0.47, 0))
		_bone("fore" + sd, "upper" + sd, Vector3(0, -0.29, 0))
	# geometria fundida por osso
	_mesh("hips", [[_cap(0.17, 0.32), Transform3D(Basis().scaled(Vector3(1.05, 1, 0.75)), Vector3(0, 0.02, 0)), pants]])
	var jacket: Color = ex.get("jacket", Color(0, 0, 0, 0))
	var has_j: bool = jacket.a > 0.5 and not dive and not ex.get("beach", false)
	var jk: int = int(ex.get("jk", 0))              # 0 aberta · 1 colete · 2 casaco fechado
	# com corpo de pele contínua (skinned) o tronco/pescoço/jaqueta vêm da malha nova; aqui só acessórios
	var chest_items := [] if skinned else [[_cap(0.055, 0.14), Transform3D(Basis(), Vector3(0, 0.56, 0)), skin]]
	if (not has_j or jk == 0) and not skinned:
		chest_items.append([_cap(0.19, 0.58), Transform3D(Basis().scaled(Vector3(1.0, 1, 0.68)), Vector3(0, 0.26, 0)), shirt])
	if has_j:
		# a jaqueta é uma casca MAIOR e mais comprida que a camiseta (antes quase do mesmo tamanho:
		# as duas "brigavam" e a camiseta furava a jaqueta em cima e embaixo)
		var jr := 0.215 if jk == 2 else 0.205
		if skinned:
			jr = 0.13
		else:
			chest_items.append([_cap(jr, 0.64), Transform3D(Basis().scaled(Vector3(1.06, 1, 0.76)), Vector3(0, 0.25, -0.004)), jacket])
		if jk == 0 and not skinned:
			chest_items.append([_box(Vector3(0.11, 0.38, 0.02)), Transform3D(Basis(), Vector3(0, 0.27, jr * 0.76 + 0.004)), shirt])
		chest_items.append([_box(Vector3(0.32, 0.06, 0.22)), Transform3D(Basis(), Vector3(0, 0.52, -0.01)), jacket.darkened(0.15)])
		if jk == 2:
			chest_items.append([_box(Vector3(0.015, 0.5, 0.02)), Transform3D(Basis(), Vector3(0, 0.26, jr * 0.76 + 0.004)), jacket.darkened(0.35)])   # zíper
	if not has_j:
		match top:
			3:  # moletom: capuz nas costas e bolso canguru
				chest_items.append([_sph(0.12), Transform3D(Basis().scaled(Vector3(1.1, 0.7, 0.6)), Vector3(0, 0.5, -0.13)), shirt.darkened(0.1)])
				chest_items.append([_box(Vector3(0.2, 0.1, 0.02)), Transform3D(Basis(), Vector3(0, 0.12, 0.135)), shirt.darkened(0.15)])
			4:  # polo: gola
				chest_items.append([_box(Vector3(0.26, 0.05, 0.2)), Transform3D(Basis(), Vector3(0, 0.53, -0.005)), shirt.lightened(0.25)])
	var fz := 0.145 if body_t in [2, 4] else 0.125      # frente do peito
	match work:
		"doctor":     # estetoscópio no pescoço e crachá
			chest_items.append([_cap(0.012, 0.4), Transform3D(Basis(Vector3.FORWARD, 0.15), Vector3(-0.07, 0.4, fz)), Color(0.1, 0.1, 0.12)])
			chest_items.append([_cap(0.012, 0.4), Transform3D(Basis(Vector3.FORWARD, -0.15), Vector3(0.07, 0.4, fz)), Color(0.1, 0.1, 0.12)])
			chest_items.append([_sph(0.025), Transform3D(Basis(), Vector3(0.0, 0.2, fz + 0.01)), Color(0.75, 0.76, 0.8)])
			chest_items.append([_box(Vector3(0.06, 0.08, 0.01)), Transform3D(Basis(), Vector3(0.1, 0.36, fz + 0.02)), Color(0.95, 0.95, 0.95)])
		"gari":       # faixas refletivas no peito e nas costas
			for zz in [fz + 0.005, -fz + 0.01]:
				chest_items.append([_box(Vector3(0.33, 0.035, 0.01)), Transform3D(Basis(), Vector3(0, 0.22, zz)), Color(0.85, 0.88, 0.85)])
				chest_items.append([_box(Vector3(0.33, 0.035, 0.01)), Transform3D(Basis(), Vector3(0, 0.33, zz)), Color(0.85, 0.88, 0.85)])
		"guard", "police":      # distintivo e rádio no ombro
			chest_items.append([_box(Vector3(0.05, 0.06, 0.01)), Transform3D(Basis(), Vector3(-0.09, 0.38, fz + 0.01)), Color(0.85, 0.7, 0.2)])
			chest_items.append([_box(Vector3(0.04, 0.08, 0.025)), Transform3D(Basis(), Vector3(0.13, 0.46, fz - 0.02)), Color(0.05, 0.05, 0.05)])
			chest_items.append([_box(Vector3(0.3, 0.04, 0.01)), Transform3D(Basis(), Vector3(0, 0.44, -fz + 0.01)), Color(0.9, 0.9, 0.9)])
		"worker":     # faixas refletivas no colete
			chest_items.append([_box(Vector3(0.3, 0.035, 0.01)), Transform3D(Basis(), Vector3(0, 0.25, fz + 0.03)), Color(0.85, 0.88, 0.85)])
			chest_items.append([_box(Vector3(0.3, 0.035, 0.01)), Transform3D(Basis(), Vector3(0, 0.25, -fz - 0.02)), Color(0.85, 0.88, 0.85)])
	if dive:
		chest_items.append([_box(Vector3(0.05, 0.5, 0.02)), Transform3D(Basis(), Vector3(0.1, 0.26, 0.135)), Color(0.1, 0.5, 0.9)])
		chest_items.append([_box(Vector3(0.05, 0.5, 0.02)), Transform3D(Basis(), Vector3(-0.1, 0.26, 0.135)), Color(0.1, 0.5, 0.9)])
		chest_items.append([_box(Vector3(0.26, 0.5, 0.12)), Transform3D(Basis(), Vector3(0, 0.3, -0.19)), Color(0.75, 0.78, 0.8)])     # cilindro de ar
	_mesh("chest", chest_items)
	var hat: int = int(ex.get("hat", 0))
	var hat_c: Color = ex.get("hat_c", Color(0.1, 0.1, 0.12))
	var mask: int = int(ex.get("mask", 0))
	var head_items := [[_sph(0.115), Transform3D(Basis().scaled(Vector3(0.9, 1.08, 1.0)), Vector3(0, 0.12, 0)), skin],
		[_sph(0.03), Transform3D(Basis().scaled(Vector3(0.4, 1, 0.7)), Vector3(-0.11, 0.12, 0)), skin],
		[_sph(0.03), Transform3D(Basis().scaled(Vector3(0.4, 1, 0.7)), Vector3(0.11, 0.12, 0)), skin]]
	if mask != 1:
		head_items.append([_sph(0.018), Transform3D(Basis(), Vector3(-0.04, 0.13, 0.103)), Color(0.04, 0.04, 0.04)])
		head_items.append([_sph(0.018), Transform3D(Basis(), Vector3(0.04, 0.13, 0.103)), Color(0.04, 0.04, 0.04)])
		head_items.append([_sph(0.022), Transform3D(Basis().scaled(Vector3(1, 1.2, 1)), Vector3(0, 0.1, 0.113)), skin])
		if body_t == 1 or body_t == 4:
			head_items.append([_sph(0.02), Transform3D(Basis().scaled(Vector3(1.3, 0.45, 0.6)), Vector3(0, 0.055, 0.105)), Color(0.62, 0.22, 0.25)])
	# cabelo: com chapéu só aparece a nuca (antes a "bola" do cabelo atravessava o boné/touca)
	if hat == 0 and mask != 1 and hair_st != 3:
		head_items.append([_sph(0.12), Transform3D(Basis().scaled(Vector3(0.96, 0.82, 1.02)), Vector3(0, 0.17, -0.015)), hair])
		match hair_st:
			1:   # comprido até os ombros
				head_items.append([_sph(0.12), Transform3D(Basis().scaled(Vector3(1.02, 1.45, 0.75)), Vector3(0, 0.03, -0.055)), hair])
				for sx in [-1.0, 1.0]:
					head_items.append([_sph(0.05), Transform3D(Basis().scaled(Vector3(0.6, 2.0, 0.9)), Vector3(sx * 0.095, 0.06, 0.0)), hair])
			2:   # coque
				head_items.append([_sph(0.06), Transform3D(Basis(), Vector3(0, 0.25, -0.1)), hair])
			4:   # rabo de cavalo
				head_items.append([_cap(0.035, 0.24), Transform3D(Basis(Vector3.RIGHT, 0.35), Vector3(0, 0.08, -0.14)), hair])
	elif hat == 0 and hair_st == 3:
		# careca: só uma faixa de cabelo em volta da nuca
		head_items.append([_sph(0.118), Transform3D(Basis().scaled(Vector3(1.0, 0.45, 0.95)), Vector3(0, 0.08, -0.02)), hair])
	elif mask != 1:
		head_items.append([_sph(0.1), Transform3D(Basis().scaled(Vector3(1.0, 0.6, 0.8)), Vector3(0, 0.11, -0.05)), hair])
	match hat:
		1, 3:   # boné (3 = aba para trás)
			var bk := -1.0 if hat == 3 else 1.0
			head_items.append([_sph(0.13), Transform3D(Basis().scaled(Vector3(0.98, 0.62, 1.02)), Vector3(0, 0.2, -0.01)), hat_c])
			head_items.append([_box(Vector3(0.2, 0.018, 0.13)), Transform3D(Basis(Vector3.RIGHT, -0.12 * bk), Vector3(0, 0.205, 0.13 * bk)), hat_c.darkened(0.1)])
		2:      # touca
			head_items.append([_sph(0.133), Transform3D(Basis().scaled(Vector3(0.97, 0.8, 1.0)), Vector3(0, 0.205, -0.012)), hat_c])
			head_items.append([_sph(0.035), Transform3D(Basis(), Vector3(0, 0.33, -0.015)), hat_c.lightened(0.2)])
		5:      # capacete de obra
			head_items.append([_sph(0.135), Transform3D(Basis().scaled(Vector3(1.0, 0.78, 1.04)), Vector3(0, 0.21, -0.005)), hat_c])
			head_items.append([_cap(0.16, 0.32), Transform3D(Basis().scaled(Vector3(1, 0.04, 1.1)), Vector3(0, 0.17, 0.0)), hat_c.darkened(0.08)])
			head_items.append([_box(Vector3(0.03, 0.03, 0.26)), Transform3D(Basis(), Vector3(0, 0.31, 0.0)), hat_c.darkened(0.12)])
		4:      # chapéu de aba
			head_items.append([_sph(0.13), Transform3D(Basis().scaled(Vector3(0.95, 0.75, 0.98)), Vector3(0, 0.22, -0.01)), hat_c])
			head_items.append([_cap(0.21, 0.42), Transform3D(Basis().scaled(Vector3(1, 0.05, 1)), Vector3(0, 0.2, -0.01)), hat_c.darkened(0.12)])
	var glasses: int = int(ex.get("glasses", 0))
	if dive:
		glasses = 5
	if glasses > 0:
		var gl: Color = [Color(0.03, 0.03, 0.035), Color(0.03, 0.03, 0.035), Color(0.2, 0.12, 0.05), Color(0.75, 0.6, 0.2), Color(0.03, 0.03, 0.035), Color(0.1, 0.4, 0.75)][glasses]
		var lens := Color(0.05, 0.05, 0.07) if glasses != 3 else Color(0.25, 0.18, 0.08)
		var w: float = 0.075 if glasses == 5 else (0.06 if glasses == 2 else 0.07)
		for gx in [-0.045, 0.045]:
			if glasses == 2:
				head_items.append([_sph(0.03), Transform3D(Basis().scaled(Vector3(1, 1, 0.3)), Vector3(gx, 0.135, 0.112)), lens])
			else:
				head_items.append([_box(Vector3(w, 0.045 if glasses != 5 else 0.06, 0.014)), Transform3D(Basis(), Vector3(gx, 0.135, 0.113)), lens if glasses != 5 else Color(0.5, 0.75, 0.85)])
		head_items.append([_box(Vector3(0.23 if glasses == 5 else 0.21, 0.012, 0.012)), Transform3D(Basis(), Vector3(0, 0.145, 0.11)), gl])
		if glasses == 5:
			head_items.append([_box(Vector3(0.25, 0.02, 0.22)), Transform3D(Basis(), Vector3(0, 0.14, 0.0)), gl])
	# máscara (só quando está no rosto): balaclava, bandana, caveira (hóquei) ou cirúrgica
	match mask:
		1:
			head_items.append([_sph(0.124), Transform3D(Basis().scaled(Vector3(0.92, 1.1, 1.02)), Vector3(0, 0.13, 0)), Color(0.06, 0.06, 0.07)])
			head_items.append([_box(Vector3(0.13, 0.035, 0.02)), Transform3D(Basis(), Vector3(0, 0.135, 0.118)), skin])
			head_items.append([_sph(0.012), Transform3D(Basis(), Vector3(-0.035, 0.135, 0.128)), Color(0.04, 0.04, 0.04)])
			head_items.append([_sph(0.012), Transform3D(Basis(), Vector3(0.035, 0.135, 0.128)), Color(0.04, 0.04, 0.04)])
		2:
			head_items.append([_sph(0.11), Transform3D(Basis().scaled(Vector3(0.95, 0.55, 1.0)), Vector3(0, 0.06, 0.012)), Color(0.65, 0.08, 0.08)])
		3:
			head_items.append([_box(Vector3(0.17, 0.2, 0.03)), Transform3D(Basis(), Vector3(0, 0.11, 0.118)), Color(0.92, 0.9, 0.84)])
			for gx in [-0.04, 0.04]:
				head_items.append([_box(Vector3(0.035, 0.03, 0.01)), Transform3D(Basis(), Vector3(gx, 0.135, 0.134)), Color(0.05, 0.05, 0.05)])
			head_items.append([_box(Vector3(0.07, 0.015, 0.01)), Transform3D(Basis(), Vector3(0, 0.06, 0.134)), Color(0.05, 0.05, 0.05)])
		4:
			head_items.append([_box(Vector3(0.14, 0.07, 0.02)), Transform3D(Basis(), Vector3(0, 0.085, 0.115)), Color(0.55, 0.78, 0.88)])
	_mesh("head", head_items)
	for sd in ["L", "R"]:
		_mesh("thigh" + sd, [[_cap(0.085, 0.5), Transform3D(Basis(), Vector3(0, -0.23, 0)), pants]])
		var shin_items := [[_cap(0.065, 0.48), Transform3D(Basis(), Vector3(0, -0.23, 0)), shin_c]]
		if shorts:
			shin_items.append([_cap(0.075, 0.12), Transform3D(Basis(), Vector3(0, 0.0, 0)), pants])
		match shoes if not dive else 9:
			1:   # bota: cano alto
				shin_items.append([_box(Vector3(0.13, 0.1, 0.29)), Transform3D(Basis(), Vector3(0, -0.47, 0.05)), shoe])
				shin_items.append([_cap(0.075, 0.24), Transform3D(Basis(), Vector3(0, -0.38, 0)), shoe])
			2:   # chinelo: sola fina e pé à mostra
				shin_items.append([_box(Vector3(0.1, 0.06, 0.25)), Transform3D(Basis(), Vector3(0, -0.47, 0.05)), skin])
				shin_items.append([_box(Vector3(0.11, 0.02, 0.27)), Transform3D(Basis(), Vector3(0, -0.505, 0.05)), shoe])
			3:   # sapato social
				shin_items.append([_box(Vector3(0.1, 0.07, 0.28)), Transform3D(Basis(), Vector3(0, -0.47, 0.06)), shoe])
			9:   # nadadeiras
				shin_items.append([_box(Vector3(0.14, 0.04, 0.48)), Transform3D(Basis(), Vector3(0, -0.49, 0.16)), shoe])
			_:   # tênis: cabedal colorido e sola branca
				shin_items.append([_box(Vector3(0.11, 0.08, 0.27)), Transform3D(Basis(), Vector3(0, -0.465, 0.05)), shoe])
				shin_items.append([_box(Vector3(0.115, 0.025, 0.28)), Transform3D(Basis(), Vector3(0, -0.5, 0.05)), Color(0.95, 0.95, 0.94)])
		_mesh("shin" + sd, shin_items)
		if has_j and jk != 1:
			_mesh("upper" + sd, [[_cap(0.068, 0.34), Transform3D(Basis(), Vector3(0, -0.14, 0)), jacket]])
			_mesh("fore" + sd, [[_cap(0.056, 0.26), Transform3D(Basis(), Vector3(0, -0.11, 0)), jacket],
				[_sph(0.05), Transform3D(Basis().scaled(Vector3(0.8, 1.1, 0.6)), Vector3(0, -0.3, 0)), skin]])
			continue
		var arm_c: Color = skin if (top == 1 and not (has_j and jk == 1)) or (top == 1 and not has_j) else shirt
		if has_j and jk == 1:
			arm_c = shirt if top != 1 else skin
		_mesh("upper" + sd, [[_cap(0.06, 0.32), Transform3D(Basis(), Vector3(0, -0.14, 0)), arm_c]])
		var long_sl: bool = (top == 2 or top == 3) and not ex.get("beach", false)
		_mesh("fore" + sd, [[_cap(0.049 if long_sl else 0.047, 0.28), Transform3D(Basis(), Vector3(0, -0.13, 0)), shirt if long_sl else skin],
			[_sph(0.05), Transform3D(Basis().scaled(Vector3(0.8, 1.1, 0.6)), Vector3(0, -0.3, 0)), skin if not dive else Color(0.05, 0.05, 0.06)]])
	if skinned:
		# as peças antigas (cápsulas) ficam escondidas: só voltam a aparecer num membro arrancado (gore)
		for bn in ["hips", "thighL", "thighR", "shinL", "shinR", "upperL", "upperR", "foreL", "foreR"]:
			for c in bones[bn].get_children():
				if c is MeshInstance3D:
					c.set_meta("classic", true)
					c.visible = false
		var arm_cc: Color = skin if top == 1 else shirt
		var fore_cc: Color = shirt if ((top == 2 or top == 3) and not ex.get("beach", false)) else skin
		if has_j and jk != 1:
			arm_cc = jacket
			fore_cc = jacket
		if dive:
			fore_cc = shirt
		_skin_body({"shirt": shirt, "pants": pants, "shin": shin_c, "skin": skin, "shoe": shoe, "shoes": (9 if dive else shoes),
			"jacket": jacket if has_j else Color(0, 0, 0, 0), "jk": jk, "arm": arm_cc, "fore": fore_cc, "hand": skin if not dive else Color(0.05, 0.05, 0.06), "shorts": shorts, "body": body_t, "bikini": ex.get("beach", false) and (body_t == 1 or body_t == 4)})
	# objeto na mão (vassoura do gari, bengala do idoso)
	var prop: String = str(ex.get("prop", ""))
	if prop != "":
		_hand_prop(prop)
	spec = {"hips": {"len": 0.3, "rad": 0.16, "mass": 12.0}, "chest": {"len": 0.55, "rad": 0.17, "mass": 22.0},
		"head": {"len": 0.24, "rad": 0.12, "mass": 5.0}}
	for sd in ["L", "R"]:
		spec["thigh" + sd] = {"len": 0.47, "rad": 0.08, "mass": 9.0}
		spec["shin" + sd] = {"len": 0.5, "rad": 0.065, "mass": 5.0}
		spec["upper" + sd] = {"len": 0.29, "rad": 0.06, "mass": 3.0}
		spec["fore" + sd] = {"len": 0.33, "rad": 0.05, "mass": 2.0}

# ---------------------------------------------------------------- corpo de pele contínua (Skeleton3D)
## Uma malha só (tronco, pescoço, braços, mãos, pernas, pés) com pesos por osso: joelhos, cotovelos,
## cintura e ombros dobram sem "bolinhas" nem buracos. Os 11 ossos (Node3D) continuam sendo o
## "motor" de todas as poses/animações; o Skeleton3D só copia as transformações deles.
const SK_ORDER := ["hips", "chest", "head", "thighL", "shinL", "thighR", "shinR", "upperL", "foreL", "upperR", "foreR"]
const SK_PARENT := {"chest": "hips", "head": "chest", "thighL": "hips", "shinL": "thighL", "thighR": "hips", "shinR": "thighR", "upperL": "chest", "foreL": "upperL", "upperR": "chest", "foreR": "upperR"}
static var _skin_cache := {}
static var _skin_res: Skin
static var SKMISS := 0
func _skin_body(c: Dictionary) -> void:
	_skel = Skeleton3D.new()
	add_child(_skel)
	for i in SK_ORDER.size():
		var n: String = SK_ORDER[i]
		_skel.add_bone(n)
		_bidx[n] = i
		if SK_PARENT.has(n):
			_skel.set_bone_parent(i, _bidx[SK_PARENT[n]])
		_skel.set_bone_rest(i, Transform3D(Basis(), bones[n].position))
		_skel.set_bone_pose_position(i, bones[n].position)
	# a malha guarda só o NÚMERO da peça em cada vértice (cor = slot/16); as cores de verdade vão por
	# parâmetro de instância no shader (`_skin_shader`). Assim a mesma malha serve para todas as roupas
	# com o mesmo formato (cada NPC montava ~3 mil vértices em GDScript = carregamento lento)
	var pal := {}
	c = c.duplicate()
	c["shoe_d"] = (c.shoe as Color).darkened(0.3)
	c["sole"] = Color(0.93, 0.93, 0.92)
	for i in SLOTS.size():
		var k: String = SLOTS[i]
		var real: Color = c[k]
		pal[k] = real
		c[k] = Color((float(i) + 0.5) / 16.0, 0.0, 0.0, 1.0 if real.a > 0.5 else 0.0)
	_skin_pal = pal
	var skey := str(c)
	if _skin_cache.has(skey):
		_skin_finish(_skin_cache[skey])
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shirt: Color = c.shirt
	var jack: Color = c.jacket
	var top_c: Color = jack if jack.a > 0.5 else shirt
	# tronco (anéis de baixo para cima): y, rx, rz, z do centro, pesos
	var torso := [
		[0.84, 0.13, 0.10, 0.0, [["hips", 1.0]], c.pants],
		[0.90, 0.165, 0.115, 0.0, [["hips", 1.0]], c.pants],
		[0.98, 0.175, 0.12, 0.0, [["hips", 1.0]], c.pants],
		[1.05, 0.165, 0.112, 0.005, [["hips", 0.6], ["chest", 0.4]], top_c],
		[1.13, 0.152, 0.105, 0.01, [["chest", 0.8], ["hips", 0.2]], top_c],
		[1.25, 0.17, 0.12, 0.012, [["chest", 1.0]], top_c],
		[1.37, 0.19, 0.13, 0.015, [["chest", 1.0]], top_c],
		[1.46, 0.2, 0.125, 0.005, [["chest", 1.0]], top_c],
		[1.52, 0.19, 0.105, -0.005, [["chest", 1.0]], top_c],
		[1.565, 0.13, 0.085, -0.01, [["chest", 1.0]], top_c],
		[1.585, 0.075, 0.065, -0.008, [["chest", 1.0]], top_c],
		[1.6, 0.058, 0.055, 0.0, [["chest", 0.6], ["head", 0.4]], c.skin],
		[1.7, 0.052, 0.052, 0.01, [["head", 1.0]], c.skin]]
	# tipos de corpo: mulher (quadril largo, cintura fina, busto, ombros estreitos), forte (barriga),
	# magro — a mesma "receita" de anéis com outras larguras
	var bt: int = int(c.get("body", 0))
	var fem := bt == 1 or bt == 4
	var heavy := bt == 2 or bt == 4
	if bt != 0:
		for ri in torso.size():
			var rg: Array = torso[ri]
			var y: float = rg[0]
			if fem:
				if y > 0.88 and y < 0.92:
					rg[1] *= 1.1
				elif y > 0.95 and y < 1.0:
					rg[1] *= 1.2
					rg[2] *= 1.08
				elif y > 1.04 and y < 1.06:
					rg[1] *= 1.08
				elif y > 1.1 and y < 1.16:
					rg[1] *= 0.84
					rg[2] *= 0.9
				elif y > 1.2 and y < 1.3:
					rg[2] *= 1.12
					rg[3] += 0.012
				elif y > 1.3 and y < 1.4 and not heavy:
					rg[2] *= 1.22
					rg[3] += 0.025
				elif y > 1.42 and y < 1.53:
					rg[1] *= 0.88
			if heavy:
				if y > 1.0 and y < 1.4:
					rg[1] *= 1.32
					rg[2] *= 1.6
					rg[3] += 0.05 if y < 1.3 else 0.03
				elif y > 1.42 and y < 1.53:
					rg[1] *= 1.12
					rg[2] *= 1.2
				elif y < 1.0:
					rg[1] *= 1.15
					rg[2] *= 1.2
			if bt == 3 and y < 1.55:
				rg[1] *= 0.85
				rg[2] *= 0.88
	# biquíni: calcinha no quadril, sutiã no busto, o resto do tronco à mostra
	if c.get("bikini", false):
		for rg in torso:
			var yb: float = rg[0]
			if yb < 0.95:
				rg[5] = c.pants
			elif yb > 1.2 and yb < 1.42:
				rg[5] = c.shirt
			elif yb < 1.59:
				rg[5] = c.skin
	var lw: float = 0.88 if fem and not heavy else (1.2 if heavy else (0.86 if bt == 3 else 1.0))
	var ax := 0.235 + (0.03 if heavy else (-0.012 if fem or bt == 3 else 0.0))      # braço mais para fora no forte
	_tube(st, torso, Vector3.ZERO, 16, true, jack.a > 0.5 and int(c.jk) == 0, shirt, true)
	for s in [-1.0, 1.0]:
		var sd := "L" if s < 0 else "R"
		var up := "upper" + sd
		var fo := "fore" + sd
		var th := "thigh" + sd
		var sh := "shin" + sd
		# braço: do ombro (dentro do tronco) até o punho, cotovelo dobra com peso misto
		var arm := [
			[1.57, 0.06, 0.06, 0.0, [[up, 0.6], ["chest", 0.4]], c.arm],
			[1.5, 0.072, 0.07, 0.0, [[up, 1.0]], c.arm],
			[1.38, 0.064, 0.062, 0.0, [[up, 1.0]], c.arm],
			[1.29, 0.052, 0.05, 0.0, [[up, 0.75], [fo, 0.25]], c.arm if c.arm == c.fore else c.fore],
			[1.24, 0.05, 0.048, 0.0, [[up, 0.5], [fo, 0.5]], c.fore],
			[1.18, 0.052, 0.05, 0.0, [[fo, 1.0]], c.fore],
			[1.05, 0.043, 0.04, 0.0, [[fo, 1.0]], c.fore],
			[0.95, 0.036, 0.032, 0.0, [[fo, 1.0]], c.hand]]
		if lw != 1.0:
			for rg in arm:
				rg[1] *= lw
				rg[2] *= lw
		_tube(st, arm, Vector3(ax * s, 0, 0), 10, false, false, shirt)
		# ombro (deltoide): fecha o topo do braço — o tubo é aberto em cima e de cima dava para ver
		# através do ombro (o tronco afina para o pescoço antes de chegar no braço)
		_blob(st, Vector3((ax - 0.013) * s, 1.527, -0.004), Vector3(0.07, 0.048, 0.064) * (lw if heavy else 1.0), up, c.arm)
		_blob(st, Vector3(ax * s, 0.885, 0.005), Vector3(0.042, 0.07, 0.03), fo, c.hand)        # mão
		_blob(st, Vector3(ax * s - 0.02 * s, 0.9, 0.03), Vector3(0.015, 0.03, 0.015), fo, c.hand)   # polegar
		# perna: da virilha (dentro do quadril) até o tornozelo, joelho com peso misto
		var low_c: Color = c.shin
		var boot: bool = int(c.shoes) == 1
		var leg := [
			[0.97, 0.095, 0.095, 0.0, [[th, 0.7], ["hips", 0.3]], c.pants],
			[0.86, 0.098, 0.098, 0.005, [[th, 1.0]], c.pants],
			[0.72, 0.084, 0.086, 0.01, [[th, 1.0]], c.pants],
			[0.58, 0.064, 0.066, 0.01, [[th, 0.75], [sh, 0.25]], c.pants if not c.shorts else c.shin],
			[0.51, 0.06, 0.062, 0.012, [[th, 0.5], [sh, 0.5]], low_c],
			[0.44, 0.06, 0.064, 0.0, [[sh, 1.0]], low_c],
			[0.3, 0.056, 0.062, -0.01, [[sh, 1.0]], low_c if not boot else c.shoe],
			[0.15, 0.044, 0.046, 0.0, [[sh, 1.0]], low_c if not boot else c.shoe],
			[0.06, 0.04, 0.042, 0.0, [[sh, 1.0]], low_c if not boot else c.shoe]]
		if c.shorts:
			leg[3][5] = c.pants
		if c.get("bikini", false):
			leg[1][5] = c.shin
			leg[2][5] = c.shin
			leg[3][5] = c.shin
		if lw != 1.0 or fem:
			var lwl: float = lw * (1.06 if fem else 1.0)
			for li in leg.size():
				if li < 4:
					leg[li][1] *= lwl
					leg[li][2] *= lwl
		_tube(st, leg, Vector3(0.1 * s, 0, 0), 10, false, false, shirt)
		# pé / calçado
		match int(c.shoes):
			2:   # chinelo
				_blob(st, Vector3(0.1 * s, 0.035, 0.05), Vector3(0.05, 0.035, 0.12), sh, c.skin)
				_box_sk(st, Vector3(0.11, 0.02, 0.27), Vector3(0.1 * s, 0.01, 0.05), sh, c.shoe)
			9:   # nadadeira
				_box_sk(st, Vector3(0.13, 0.05, 0.22), Vector3(0.1 * s, 0.03, 0.04), sh, c.shoe)
				_box_sk(st, Vector3(0.15, 0.02, 0.3), Vector3(0.1 * s, 0.015, 0.25), sh, c.shoe)
			3:   # sapato
				_blob(st, Vector3(0.1 * s, 0.04, 0.05), Vector3(0.055, 0.045, 0.14), sh, c.shoe)
			_:   # tênis / bota: cabedal + sola clara
				_blob(st, Vector3(0.1 * s, 0.05, 0.05), Vector3(0.058, 0.055, 0.14), sh, c.shoe)
				_box_sk(st, Vector3(0.115, 0.03, 0.28), Vector3(0.1 * s, 0.015, 0.05), sh, c.sole if not boot else c.shoe_d)
	var mesh := st.commit()
	SKMISS += 1
	if _skin_cache.size() > 400:
		_skin_cache.clear()
	_skin_cache[skey] = mesh
	_skin_finish(mesh)

const SLOTS := ["pants", "shirt", "jacket", "skin", "arm", "fore", "hand", "shin", "shoe", "shoe_d", "sole"]
var _skin_pal := {}
static var _skin_mat: ShaderMaterial
static var _pal_mats := {}
static func _skin_shader() -> ShaderMaterial:
	if _skin_mat == null:
		var code := "shader_type spatial;\nrender_mode cull_back;\n"
		for i in SLOTS.size():
			code += "uniform vec4 p%d : source_color = vec4(1.0);\n" % i
		code += "varying vec3 col;\nvoid vertex() {\n\tint i = int(COLOR.r * 16.0);\n\tvec4 c = p0;\n"
		for i in range(1, SLOTS.size()):
			code += "\tif (i == %d) c = p%d;\n" % [i, i]
		code += "\tcol = c.rgb;\n}\nvoid fragment() {\n\tALBEDO = col;\n\tROUGHNESS = 0.78;\n}\n"
		var sh := Shader.new()
		sh.code = code
		_skin_mat = ShaderMaterial.new()
		_skin_mat.shader = sh
	return _skin_mat

func _skin_finish(mesh: Mesh) -> void:
	_skin_mi = MeshInstance3D.new()
	_skin_mi.mesh = mesh
	# 1 material por paleta (mesmo shader: não compila de novo); instance uniform não existe no modo
	# de compatibilidade (OpenGL), que o celular usa se não tiver Vulkan
	var mkey := str(_skin_pal)
	var mat: ShaderMaterial = _pal_mats.get(mkey)
	if mat == null:
		mat = _skin_shader().duplicate()
		for i in SLOTS.size():
			mat.set_shader_parameter("p%d" % i, _skin_pal[SLOTS[i]])
		if _pal_mats.size() > 600:
			_pal_mats.clear()
		_pal_mats[mkey] = mat
	_skin_mi.material_override = mat
	_skel.add_child(_skin_mi)
	_skin_mi.skeleton = NodePath("..")
	if _skin_res == null:
		_skin_res = _skel.create_skin_from_rest_transforms()     # descanso igual para todos: 1 Skin só
	_skin_mi.skin = _skin_res
	process_priority = 100
	set_process(true)

func _w4(st: SurfaceTool, ws: Array) -> void:
	var bi := PackedInt32Array([0, 0, 0, 0])
	var bw := PackedFloat32Array([0, 0, 0, 0])
	for k in mini(ws.size(), 4):
		bi[k] = _bidx[ws[k][0]]
		bw[k] = ws[k][1]
	st.set_bones(bi)
	st.set_weights(bw)

## tubo vertical por anéis elípticos (cada anel com cor e pesos próprios)
func _tube(st: SurfaceTool, rings: Array, off: Vector3, seg: int, cap_bottom: bool, open_front: bool, strip_c: Color, up := false) -> void:
	for i in rings.size() - 1:
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in seg:
			var a0 := float(k) / seg * TAU
			var a1 := float(k + 1) / seg * TAU
			var quad := [[r0, a0], [r1, a0], [r1, a1], [r0, a1]]
			var pts := []
			for q in quad:
				var rr: Array = q[0]
				var a: float = q[1]
				var p := off + Vector3(cos(a) * float(rr[1]), float(rr[0]), float(rr[3]) + sin(a) * float(rr[2]))
				var n := Vector3(cos(a) / float(rr[1]), 0, sin(a) / float(rr[2])).normalized()
				# cor do trecho inteiro = a do anel mais perto do tronco (borda nítida, sem degradê)
				var col: Color = (r1[5] if up else r0[5])
				# jaqueta aberta: faixa da camiseta na frente do peito
				if open_front and float(rr[0]) > 1.08 and float(rr[0]) < 1.53 and absf(angle_difference(a, PI * 0.5)) < 0.32:
					col = strip_c
				pts.append([p, n, col, rr[4]])
			# horário visto de fora (Godot: frente = sentido horário); tubo que desce (braço/perna) inverte
			var order: Array = [0, 2, 1, 0, 3, 2] if float(r1[0]) > float(r0[0]) else [0, 1, 2, 0, 2, 3]
			for idx in order:
				var v: Array = pts[idx]
				st.set_color(v[2])
				st.set_normal(v[1])
				_w4(st, v[3])
				st.add_vertex(v[0])
	if cap_bottom:
		var r: Array = rings[0]
		var cc := off + Vector3(0, float(r[0]) - 0.02, float(r[3]))
		for k in seg:
			var a0 := float(k) / seg * TAU
			var a1 := float(k + 1) / seg * TAU
			var p0 := off + Vector3(cos(a0) * float(r[1]), float(r[0]), float(r[3]) + sin(a0) * float(r[2]))
			var p1 := off + Vector3(cos(a1) * float(r[1]), float(r[0]), float(r[3]) + sin(a1) * float(r[2]))
			for v in [cc, p0, p1]:
				st.set_color(r[5])
				st.set_normal(Vector3.DOWN)
				_w4(st, r[4])
				st.add_vertex(v)

## elipsoide rígido preso a um osso (mão, pé)
func _blob(st: SurfaceTool, c: Vector3, r: Vector3, bone: String, col: Color) -> void:
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 8
	sm.rings = 5
	_arr_sk(st, MCPU.prim(sm), Transform3D(Basis().scaled(r), c), bone, col)

func _box_sk(st: SurfaceTool, size: Vector3, c: Vector3, bone: String, col: Color) -> void:
	_arr_sk(st, MCPU.box(size), Transform3D(Basis(), c), bone, col)

func _arr_sk(st: SurfaceTool, arr: Array, xf: Transform3D, bone: String, col: Color) -> void:
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	for i in arr[Mesh.ARRAY_INDEX]:
		st.set_color(col)
		st.set_normal((xf.basis.inverse().transposed() * ns[i]).normalized())
		_w4(st, [[bone, 1.0]])
		st.add_vertex(xf * vs[i])

## copia a pose dos 11 ossos (Node3D) para o Skeleton3D; no ragdoll, a pose vem dos corpos rígidos
var _far_chk_t := 0.0
var _hid_now := false
## Lote 49: tempo deste script por quadro (top 3 de CPU no contador; só mede com prof_on)
func _process(_dt: float) -> void:
	if not prof_on:
		_process_body(_dt)
		return
	var _pt0 := Time.get_ticks_usec()
	_process_body(_dt)
	prof_us += Time.get_ticks_usec() - _pt0

func _process_body(_dt: float) -> void:
	if _skel == null or not is_instance_valid(_skel):
		set_process(false)
		return
	if not ragdolled:
		if _lod_d > 0.0:
			# (Lote 36) distância checada 8×/s (antes todo quadro); longe ou escondido não copia os ossos
			_far_chk_t -= _dt
			if _far_chk_t <= 0.0:
				_far_chk_t = 0.125
				var cam := get_viewport().get_camera_3d()
				if cam:
					var fd: float = _lod_d + 2.0
					_far_now = global_position.distance_squared_to(cam.global_position) > fd * fd
					_hid_now = not is_visible_in_tree()
		if _far_now or _hid_now:
			return          # longe: só o boneco simples aparece (o esqueleto não precisa ser atualizado)
		for n in SK_ORDER:
			var b: Node3D = bones[n]
			var i: int = _bidx[n]
			_skel.set_bone_pose_position(i, b.position)
			_skel.set_bone_pose_rotation(i, b.quaternion)
			_skel.set_bone_pose_scale(i, Vector3.ONE * (0.001 if not b.visible else 1.0) * b.scale)
		return
	# ragdoll: osso = corpo rígido (relativo ao corpo do osso pai); membro arrancado some da pele
	if parts.size() < RAG_ORDER.size():
		return
	var rb := {}
	for k in RAG_ORDER.size():
		rb[RAG_ORDER[k]] = parts[k]
	# Lote 54: o osso fica no comprimento dele (posição da pose = a de antes de cair) e só gira com o
	# corpo rígido — antes copiava a posição relativa dos corpos rígidos, e quando a junta abria
	# (atropelamento, queda forte) ou o membro era arrancado e voava longe, a pele esticava até lá.
	# Membro arrancado: o osso fica parado no lugar (escala ~0) = coto, sem "fio" de pele.
	for n in SK_ORDER:
		if n == "hips":
			continue
		var i: int = _bidx[n]
		_skel.set_bone_pose_position(i, (bones[n] as Node3D).position)
		if _cut.has(n) or not is_instance_valid(rb[n]) or not is_instance_valid(rb[SK_PARENT[n]]):
			_skel.set_bone_pose_rotation(i, (bones[n] as Node3D).quaternion)
			continue
		var lx: Transform3D = (rb[SK_PARENT[n]] as Node3D).global_transform.affine_inverse() * (rb[n] as Node3D).global_transform
		_skel.set_bone_pose_rotation(i, lx.basis.get_rotation_quaternion())

func _bone(name: String, parent, pos: Vector3) -> void:
	var b := Node3D.new()
	b.name = name
	b.position = pos
	if parent == null:
		add_child(b)
	else:
		bones[parent].add_child(b)
	bones[name] = b

## primitivas e malhas por osso em cache (carregamento: cada pessoa montava ~15 malhas em GDScript;
## agora quem tem a mesma roupa/cor reaproveita a malha pronta — nada altera essas malhas depois)
static var _prims := {}
static var _parts := {}
static func _prim(key: String, make: Callable) -> Array:
	if not _prims.has(key):
		var m: Mesh = make.call()
		_prims[key] = [key, MCPU.prim(m)]
	return _prims[key]

func _cap(r: float, h: float) -> Array:
	return _prim("c%.4f_%.4f" % [r, h], func() -> Mesh:
		var c := CapsuleMesh.new()
		c.radius = r
		c.height = maxf(h, r * 2.0)
		c.radial_segments = 8
		c.rings = 2
		return c)

func _sph(r: float) -> Array:
	return _prim("s%.4f" % r, func() -> Mesh:
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = 8
		s.rings = 4
		return s)

func _box(size: Vector3) -> Array:
	return _prim("b%.4f_%.4f_%.4f" % [size.x, size.y, size.z], func() -> Mesh:
		var b := BoxMesh.new()
		b.size = size
		return b)

func _mesh(bone: String, items: Array) -> void:
	var key := ""
	for it in items:
		key += it[0][0] + str(it[1]) + (it[2] as Color).to_html() + ";"
	var mesh: Mesh = _parts.get(key)
	if mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for it in items:
			var arr: Array = it[0][1]
			var xf: Transform3D = it[1]
			var col: Color = it[2]
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for i in ix:
				st.set_color(col)
				st.set_normal((xf.basis * ns[i]).normalized())
				st.add_vertex(xf * vs[i])
		mesh = st.commit()
		if _parts.size() > 3000:
			_parts.clear()
		_parts[key] = mesh
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material()
	bones[bone].add_child(mi)

## pessoa vista de longe: troca os 11 ossos por um boneco simples (~100 triângulos, 1 malha) e
## deixa de animar (animate() sai cedo). Perto volta o modelo completo.
var _proxy: MeshInstance3D
var _lod_d := 0.0
var _far_now := false
func set_far(dist: float) -> void:
	_lod_d = minf(M.lod_person(), dist)
	if _skin_mi:
		_skin_mi.visibility_range_end = _lod_d
		_skin_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for b in bones.values():
		for c in b.get_children():
			if c is MeshInstance3D:
				c.visibility_range_end = _lod_d
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _proxy == null:
		var pkey: String = (_pc[0] as Color).to_html() + (_pc[1] as Color).to_html() + (_pc[2] as Color).to_html()
		if _parts.has(pkey):
			_proxy = MeshInstance3D.new()
			_proxy.mesh = _parts[pkey]
			_proxy.material_override = material()
			_proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_proxy)
	if _proxy == null:
		var pkey: String = (_pc[0] as Color).to_html() + (_pc[1] as Color).to_html() + (_pc[2] as Color).to_html()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var add := func(size: Vector3, pos: Vector3, col: Color) -> void:
			var arr: Array = MCPU.box(size)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for i in arr[Mesh.ARRAY_INDEX]:
				st.set_color(col)
				st.set_normal(ns[i])
				st.add_vertex(vs[i] + pos)
		add.call(Vector3(0.42, 0.62, 0.24), Vector3(0, 1.3, 0), _pc[0])      # tronco
		add.call(Vector3(0.36, 0.86, 0.2), Vector3(0, 0.5, 0), _pc[1])       # pernas
		add.call(Vector3(0.22, 0.25, 0.22), Vector3(0, 1.72, 0), _pc[2])     # cabeça
		add.call(Vector3(0.6, 0.12, 0.14), Vector3(0, 1.5, 0), _pc[0])       # ombros
		_proxy = MeshInstance3D.new()
		_proxy.mesh = st.commit()
		_parts[pkey] = _proxy.mesh
		_proxy.material_override = material()
		_proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_proxy)
	_proxy.visibility_range_begin = _lod_d
	_proxy.visibility_range_end = dist
	_proxy.visible = not ragdolled

## speed em m/s (0 = parado). Animação procedural: passada com fase por perna, joelho dobrando no
## balanço, quadril sobe/desce e gira, tronco contra-gira, inclinação na corrida, transição suave.
var _w := 0.0
var _run := 0.0
var _t := 0.0
# etapa 1c: curva (inclinação), aterrissagem, parado "vivo", recuperação na água
var _yaw_prev := 0.0
var _turn := 0.0
var _was_air := false
var _last_vy := 0.0
var _land_t := 0.0
var _land_k := 0.0
var _land_t0 := 0.3
var _wr := 9.0            # recuperação na água (tempo desde o fim do ragdoll)
var _wr_down := false
const WR_T := 1.4
func start_water_recover(face_down: bool) -> void:
	_wr = 0.0
	_wr_down = face_down

## fase própria de cada pessoa (NPCs parados não respiram/olham em sincronia)
func _io() -> float:
	return float(get_instance_id() % 997) * 0.731

var stoop := 0.0          # idoso: costas curvadas (somado por cima da animação)
var _stoop_on := 0.0
var look_yaw := 0.0       # cabeça virada para algo (ex.: olhando o jogador ao passar), somada à animação
var _look_on := 0.0
func animate(speed: float, dt: float) -> void:
	if stoop > 0.0 and bones.has("chest"):
		bones.chest.rotation.x -= _stoop_on
		bones.head.rotation.x += _stoop_on * 0.55
	if _look_on != 0.0 and bones.has("head"):
		bones.head.rotation.y -= _look_on
		bones.chest.rotation.y -= _look_on * 0.3
	_animate_core(speed, dt)
	if bones.has("head") and not ragdolled and (absf(look_yaw) > 0.001 or absf(_look_on) > 0.001):
		var nv := lerpf(_look_on, clampf(look_yaw, -1.25, 1.25), minf(1.0, dt * 5.0))
		if absf(nv) < 0.002 and look_yaw == 0.0:
			nv = 0.0
		_look_on = nv
		bones.head.rotation.y += _look_on
		bones.chest.rotation.y += _look_on * 0.3
	if stoop > 0.0 and bones.has("chest") and not ragdolled:
		_stoop_on = stoop
		bones.chest.rotation.x += _stoop_on
		bones.head.rotation.x -= _stoop_on * 0.55

var _prop_n: Node3D = null
func _hand_prop(kind: String) -> void:
	var n := Node3D.new()
	var wood := Color(0.45, 0.3, 0.16)
	var items: Array = []
	if kind == "broom":
		items = [[_box(Vector3(0.03, 1.3, 0.03)), Transform3D(Basis(), Vector3(0, -0.35, 0.02)), wood],
			[_box(Vector3(0.32, 0.12, 0.06)), Transform3D(Basis(), Vector3(0, -1.02, 0.02)), Color(0.2, 0.55, 0.2)]]
	elif kind == "cane":
		items = [[_box(Vector3(0.025, 0.85, 0.025)), Transform3D(Basis(), Vector3(0, -0.6, 0.03)), Color(0.25, 0.16, 0.1)],
			[_box(Vector3(0.025, 0.025, 0.12)), Transform3D(Basis(), Vector3(0, -0.18, 0.06)), Color(0.25, 0.16, 0.1)]]
	for it in items:
		var mi := MeshInstance3D.new()
		var mm := ArrayMesh.new()
		mm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (it[0] as Array)[1])
		mi.mesh = mm
		mi.transform = it[1]
		mi.material_override = M.plain(it[2], 0.8)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
	bones.foreR.add_child(n)
	n.position = Vector3(0, -0.28, 0.03)
	_prop_n = n

func _animate_core(speed: float, dt: float) -> void:
	if ragdolled:
		return
	# longe da câmera: só o boneco simples aparece, não precisa mexer os ossos
	# (Lote 40: menos quem está SENTADO — o motorista/motociclista recebe a pose uma vez só, ao nascer;
	# se nascesse longe ficava em pé "dentro" da moto quando você chegava perto)
	if _lod_d > 0.0 and not sitting:
		var cam := get_viewport().get_camera_3d()
		if cam:
			_far_now = global_position.distance_squared_to(cam.global_position) > (_lod_d + 2.0) * (_lod_d + 2.0)
			if _far_now:
				return
	_t += dt
	var th: Array = [bones.thighL, bones.thighR]
	var sh: Array = [bones.shinL, bones.shinR]
	var up: Array = [bones.upperL, bones.upperR]
	var fo: Array = [bones.foreL, bones.foreR]
	for k in 2:
		th[k].rotation = Vector3.ZERO
		sh[k].rotation = Vector3.ZERO
		up[k].rotation = Vector3.ZERO
		fo[k].rotation = Vector3.ZERO
	bones.chest.rotation = Vector3.ZERO
	bones.head.rotation = Vector3.ZERO
	bones.hips.rotation = Vector3.ZERO
	bones.hips.position.y = 0.98
	bones.hips.position.x = 0.0
	if gun and is_instance_valid(gun):
		gun.visible = (not swimming or gun_kind == "harpoon") and not hide_gun
		if not aiming or swimming:
			gun.basis = Basis()
	# guinada por segundo (para inclinar o corpo na curva)
	var yaw_now: float = global_transform.basis.get_euler().y
	var dy := wrapf(yaw_now - _yaw_prev, -PI, PI)
	_yaw_prev = yaw_now
	if dt > 0.0001:
		_turn = lerpf(_turn, clampf(dy / dt, -6.0, 6.0), minf(1.0, dt * 6.0))
	if swimming:
		_swim(speed, dt, th, sh, up, fo)
		return
	if crawling:
		_crawl(speed, dt, th, sh, up, fo)
		return
	_wr = 9.0
	var wt := clampf(speed / 1.4, 0.0, 1.0)
	_w = lerpf(_w, wt, minf(1.0, dt * 7.0))
	_run = lerpf(_run, clampf((speed - 2.6) / 3.0, 0.0, 1.0), minf(1.0, dt * 5.0))
	if speed > 0.05:
		phase += dt * lerpf(5.4, 9.2, _run) * clampf(speed / 1.2, 0.6, 1.4)
	if pose == "getup":
		_gu += dt
		pose_t = clampf(_gu / GETUP_T, 0.0, 1.0)
		if _gu >= GETUP_T:
			pose = ""
	if pose != "":
		_pose(dt, th, sh, up, fo)
		return
	# no ar (pulo/queda curta): joelhos dobrados subindo, pernas abrindo e braços equilibrando caindo
	if airborne and not sitting:
		_air_t += dt
		_was_air = true
		_last_vy = air_vy
		if air_vy < -8.0 and _air_t > 0.35:
			# queda longa: braços girando e pernas "pedalando" no ar, tronco jogado para trás
			var fk := clampf((-air_vy - 8.0) / 4.0, 0.0, 1.0)
			var ft := _air_t * 9.0
			bones.chest.rotation.x = -0.25 * fk
			bones.head.rotation.x = -0.35 * fk
			for k4 in 2:
				var sg4 := 1.0 if k4 == 0 else -1.0
				var ph4 := ft + k4 * PI
				th[k4].rotation = Vector3(-0.6 + sin(ph4) * 0.7, 0, sg4 * 0.15)
				sh[k4].rotation.x = 0.7 + maxf(0.0, cos(ph4)) * 0.9
				if not aiming and arm_pose == "":
					up[k4].rotation = Vector3(-1.6 + sin(ft * 1.3 + k4 * 2.1) * 1.4, 0, sg4 * (1.1 + cos(ft + k4) * 0.4))
					fo[k4].rotation.x = -0.4 - maxf(0.0, sin(ft + k4)) * 0.6
			return
		var rise := clampf(air_vy / 6.0, -1.0, 1.0)
		var tuck := clampf(0.5 + rise * 0.5, 0.0, 1.0)
		th[0].rotation.x = lerpf(-0.25, -1.05, tuck)
		sh[0].rotation.x = lerpf(0.35, 1.35, tuck)
		th[1].rotation.x = lerpf(0.15, -0.45, tuck)
		sh[1].rotation.x = lerpf(0.25, 0.8, tuck)
		bones.chest.rotation.x = lerpf(0.05, 0.18, tuck)
		if not aiming and arm_pose == "":
			for k3 in 2:
				var sg := 1.0 if k3 == 0 else -1.0
				up[k3].rotation = Vector3(lerpf(-0.4, -1.9, tuck), 0, sg * lerpf(0.9, 0.35, tuck))
				fo[k3].rotation.x = lerpf(-0.3, -0.6, tuck)
		return
	if _was_air:
		_was_air = false
		if _air_t > 0.18 and _last_vy < -2.0:
			_land_k = clampf(-_last_vy / 10.0, 0.3, 1.0)
			_land_t = lerpf(0.22, 0.4, _land_k)
			_land_t0 = _land_t
	_air_t = 0.0
	if sitting and moto_pose:
		for k in 2:
			var sg := 1.0 if k == 0 else -1.0
			th[k].rotation = Vector3(-1.15, 0, sg * 0.18)
			sh[k].rotation.x = 1.55
			if pedal >= 0.0:
				# bicicleta: pernas girando no pedivela (uma meia volta defasada da outra)
				var pp := pedal + (0.0 if k == 0 else PI)
				th[k].rotation.x = -1.0 + sin(pp) * 0.42
				sh[k].rotation.x = 1.45 - cos(pp) * 0.4
			up[k].rotation = Vector3(-1.05, 0, sg * 0.12)
			fo[k].rotation.x = -0.35
		bones.chest.rotation.x = 0.15
		bones.head.rotation.x = -0.1
		return
	if sitting:
		# pernas cabem no assoalho do carro: com pouco espaço a canela vai para frente (antes o pé atravessava o piso)
		var shk := 1.35
		var pc = get_parent()
		if pc and pc.get("seat_floor") == null and pc.get_parent():
			pc = pc.get_parent()
		if pc and pc.get("seat_floor") != null and float(pc.seat_floor) > -5.0 and scale.y > 0.01:
			var fl: float = (float(pc.seat_floor) - position.y) / scale.y
			var room: float = 0.9 - fl
			if room < 0.5:
				shk = 1.45 - acos(clampf(room / 0.5, 0.25, 1.0))
		for k in 2:
			th[k].rotation.x = -1.45
			sh[k].rotation.x = shk
			up[k].rotation.x = -0.75
			fo[k].rotation.x = -0.55
		bones.chest.rotation.x = -0.32
		bones.head.rotation.x = 0.25
		if slumped:
			bones.chest.rotation.x = 0.75
			bones.head.rotation = Vector3(0.9, 0.12, 0.08)      # cabeça caída no volante (buzina)
			up[0].rotation.x = 0.1
			up[1].rotation.x = 0.1
		return
	# ---- passada ----
	var w := _w
	var run := _run
	var crouch := 1.0 if crouching else 0.0
	for k in 2:
		var sg := 1.0 if k == 0 else -1.0
		var p := phase + (0.0 if k == 0 else PI)
		th[k].rotation.x = -sin(p) * lerpf(0.42, 0.95, run) * w - crouch * 1.25
		sh[k].rotation.x = (0.08 + maxf(0.0, sin(p + 1.1)) * lerpf(0.65, 1.95, run) + run * 0.2) * w + crouch * 1.9
		th[k].rotation.z = sg * 0.03
		# braço oposto à perna; correndo o cotovelo fica dobrado (~85°) e o braço "bombeia",
		# cruzando um pouco na frente do corpo
		up[k].rotation.x = sin(p) * lerpf(0.35, 0.75, run) * w + run * 0.12
		up[k].rotation.z = sg * (0.07 + 0.04 * run)
		up[k].rotation.y = -sg * run * 0.2 * maxf(0.0, -sin(p))
		fo[k].rotation.x = -(0.15 + run * 1.05 + maxf(0.0, -sin(p)) * lerpf(0.3, 0.12, run) * w)
		# apoio: joelho cede um pouco no contato do calcanhar (amortece o passo)
		var contact := maxf(0.0, cos(p)) * maxf(0.0, -sin(p + 0.4))
		sh[k].rotation.x += contact * lerpf(0.18, 0.35, run) * w
	var s := sin(phase)
	var c := cos(phase)
	bones.chest.rotation.x = 0.03 * w + run * 0.2 + crouch * 0.3
	bones.chest.rotation.y = -s * lerpf(0.1, 0.16, run) * w
	bones.hips.rotation.y = s * lerpf(0.08, 0.12, run) * w
	bones.hips.rotation.z = c * 0.035 * w * (1.0 - run)
	bones.hips.position.y = 0.98 - run * 0.05 - crouch * 0.42 + absf(c) * lerpf(0.025, 0.075, run) * w + sin(_t * 1.7) * 0.005 * (1.0 - w)
	bones.head.rotation.x = -bones.chest.rotation.x * 0.6
	bones.head.rotation.y = -bones.chest.rotation.y * 0.6
	# curva: o corpo inclina para dentro (mais correndo) e a cabeça olha para onde vai
	var lean := clampf(-_turn * 0.06, -0.3, 0.3) * w * lerpf(0.4, 1.0, run)
	bones.hips.rotation.z += lean
	bones.chest.rotation.z = lean * 0.4
	bones.head.rotation.y += clampf(_turn * 0.08, -0.35, 0.35) * w
	# aterrissagem: joelhos dobram e o quadril desce por um instante
	if _land_t > 0.0:
		_land_t -= dt
		# máximo logo depois do impacto e volta suave
		var fr := clampf(_land_t / _land_t0, 0.0, 1.0)
		var lk := smoothstep(0.0, 0.75, fr) * _land_k
		bones.hips.position.y -= 0.3 * lk
		bones.chest.rotation.x += 0.3 * lk
		for k5 in 2:
			th[k5].rotation.x -= 0.85 * lk
			sh[k5].rotation.x += 1.45 * lk
			if not aiming and arm_pose == "":
				up[k5].rotation.z += (0.35 if k5 == 0 else -0.35) * lk
	if limp > 0.01 and w > 0.1:
		# mancando: a perna direita (ferida) quase não dobra e o quadril cai para ela; passo curto
		th[1].rotation.x *= 1.0 - 0.55 * limp
		sh[1].rotation.x *= 1.0 - 0.7 * limp
		bones.hips.rotation.z += sin(phase) * 0.14 * limp
		bones.chest.rotation.z = -sin(phase) * 0.1 * limp
		bones.hips.position.y -= maxf(0.0, sin(phase)) * 0.06 * limp
	if w < 0.2:
		# parado "vivo": respiração, troca de peso de uma perna para a outra (joelho solto) e,
		# de vez em quando, uma olhada para o lado — cada pessoa no seu ritmo (_io)
		var io := _io()
		var still := 1.0 - w / 0.2
		var shift := sin(_t * 0.42 + io)
		var shk := smoothstep(0.35, 0.95, absf(shift)) * signf(shift)
		bones.hips.rotation.z = shk * 0.045 * still
		bones.hips.position.x = shk * 0.025 * still
		var relax := 1 if shk > 0.0 else 0
		th[relax].rotation.x -= 0.08 * absf(shk) * still
		sh[relax].rotation.x += 0.16 * absf(shk) * still
		bones.chest.rotation.z = -shk * 0.025 * still
		bones.chest.rotation.x += sin(_t * 1.6 + io) * 0.018 * still
		var look := sin(_t * 0.23 + io * 1.7)
		if not aiming and arm_pose == "" and pose == "":
			bones.head.rotation.y += smoothstep(0.6, 0.95, absf(look)) * signf(look) * 0.55 * still
		bones.head.rotation.x += sin(_t * 0.31 + io) * 0.05 * still
		for k in 2:
			up[k].rotation.z = (0.08 if k == 0 else -0.08) + sin(_t * 1.6 + io + k) * 0.012
			fo[k].rotation.x = -0.12
	else:
		bones.hips.position.x = 0.0
	_upper(dt, up, fo)

## braços: soco/chute, arremesso, guarda, mira (pistola com duas mãos, fuzil no ombro)
func _upper(dt: float, up: Array, fo: Array) -> void:
	var th: Array = [bones.thighL, bones.thighR]
	var sh: Array = [bones.shinL, bones.shinR]
	if hurt_t > 0.0:
		hurt_t -= dt
		var hk := sin(clampf(hurt_t / 0.35, 0.0, 1.0) * PI)
		bones.chest.rotation.x -= 0.35 * hk
		bones.chest.rotation.z = 0.25 * hk * hurt_side
		bones.head.rotation.x = -0.6 * hk
		bones.head.rotation.y = 0.5 * hk * hurt_side
		for k3 in 2:
			up[k3].rotation = Vector3(-0.4 * hk, 0, (0.6 if k3 == 0 else -0.6) * hk)
		return
	if arm_hurt > 0.0 and not aiming and arm_pose == "":
		# segurando o braço ferido com a outra mão
		arm_hurt -= dt
		up[1].rotation = Vector3(-0.25, 0, -0.05)
		fo[1].rotation.x = -0.9
		up[0].rotation = Vector3(-0.7, 0, -0.55)
		fo[0].rotation.x = -1.7
		bones.chest.rotation.z = 0.08
		return
	if arm_pose == "chute":
		# segurando os freios do paraquedas acima da cabeça; o lado da curva puxa para baixo
		for k4 in 2:
			var pull: float = maxf(0.0, chute_pull) if k4 == 0 else maxf(0.0, -chute_pull)
			up[k4].rotation = Vector3(-2.55 + pull * 1.0, 0, -0.5 if k4 == 0 else 0.5)
			fo[k4].rotation.x = -0.45 - pull * 0.5
		bones.head.rotation.x = -0.1
		return
	if arm_pose == "keeper":
		# goleiro pronto: braços abertos à frente, mãos na altura da cintura
		for k3 in 2:
			up[k3].rotation = Vector3(-0.55, 0, -0.75 if k3 == 0 else 0.75)
			fo[k3].rotation.x = -0.7
		bones.head.rotation.x = 0.05
		return
	if arm_pose == "cuffed":
		# algemado: mãos juntas atrás das costas
		for k3 in 2:
			var sg3 := 1.0 if k3 == 0 else -1.0
			up[k3].rotation = Vector3(0.55, 0, sg3 * 0.28)
			fo[k3].rotation = Vector3(-0.75, sg3 * 0.5, 0)
		bones.head.rotation.x = 0.22
		return
	if arm_pose == "handsup":
		for k3 in 2:
			up[k3].rotation = Vector3(-2.75, 0, -0.4 if k3 == 0 else 0.4)
			fo[k3].rotation.x = -0.35 + sin(_t * 9.0 + k3) * 0.05
		bones.head.rotation.x = 0.15
		return
	# poses para foto (câmera do celular)
	match arm_pose:
		"selfie":     # braço direito esticado segurando o celular
			up[1].rotation = Vector3(-1.75, 0, -0.35)
			fo[1].rotation.x = -0.25
			up[0].rotation = Vector3(-0.1, 0, 0.08)
			fo[0].rotation.x = -0.3
			bones.head.rotation.x = 0.05
			return
		"peace":      # paz e amor perto do rosto + celular
			up[1].rotation = Vector3(-1.75, 0, -0.35)
			fo[1].rotation.x = -0.25
			# mão esquerda do lado do rosto fazendo o V (antes o braço passava por trás da cabeça)
			up[0].rotation = Vector3(-1.2, 0, 0.55)
			fo[0].rotation = Vector3(-1.9, 0, 0)
			bones.head.rotation.z = 0.12
			return
		"flex":       # mostrando o muque
			# braços abertos na horizontal e antebraços para CIMA (antes dobravam para frente e cruzavam)
			for k3 in 2:
				var sgf := 1.0 if k3 == 0 else -1.0
				up[k3].rotation = Vector3(0, 0, -sgf * 1.45)
				fo[k3].rotation = Vector3(0, 0, -sgf * 1.75)
			bones.chest.rotation.x = -0.12
			return
		"wave":       # tchauzinho
			up[1].rotation = Vector3(0, 0, 1.5)
			fo[1].rotation = Vector3(0, 0, 1.4 + sin(_t * 9.0) * 0.45)
			up[0].rotation = Vector3(-0.1, 0, 0.08)
			fo[0].rotation.x = -0.3
			return
		"point":      # apontando para a câmera
			up[1].rotation = Vector3(-1.55, 0, 0.05)
			fo[1].rotation.x = -0.05
			up[0].rotation = Vector3(-0.1, 0, 0.08)
			fo[0].rotation.x = -0.4
			bones.head.rotation.x = -0.1
			return
		"crossed":    # braços cruzados
			for k3 in 2:
				up[k3].rotation = Vector3(-0.55, 0, 0.2 if k3 == 0 else -0.2)
				fo[k3].rotation = Vector3(-1.75, 0.8 if k3 == 0 else -0.8, 0)
			bones.head.rotation.x = -0.12
			return
		"dance":      # dançando: quadril balança, joelhos marcam o ritmo, braços no alto
			var bt := _t * 6.0 + _seed_ph
			bones.hips.rotation.z = sin(bt) * 0.12
			bones.hips.rotation.y = sin(bt * 0.5) * 0.25
			bones.hips.position.y = 0.98 - absf(sin(bt)) * 0.06
			for k3 in 2:
				var sg := 1.0 if k3 == 0 else -1.0
				th[k3].rotation.x = -0.15 - maxf(0.0, sin(bt + k3 * PI)) * 0.35
				sh[k3].rotation.x = 0.25 + maxf(0.0, sin(bt + k3 * PI)) * 0.5
				up[k3].rotation = Vector3(-2.2 + sin(bt + k3 * PI) * 0.5, 0, sg * 0.45)
				fo[k3].rotation.x = -0.7 + sin(bt * 2.0) * 0.3
			bones.head.rotation.x = sin(bt) * 0.12
			return
		"drink":      # copo na mão; de vez em quando leva à boca
			var sip := clampf((sin(_t * 0.9 + _seed_ph) - 0.55) * 4.0, 0.0, 1.0)
			up[1].rotation = Vector3(lerpf(-0.35, -1.05, sip), 0, lerpf(-0.12, -0.45, sip))
			fo[1].rotation.x = lerpf(-1.3, -2.35, sip)
			up[0].rotation = Vector3(-0.1, 0, 0.1)
			fo[0].rotation.x = -0.3
			bones.head.rotation.x = -0.2 * sip
			return
		"photo":      # celular na frente tirando foto
			for k3 in 2:
				up[k3].rotation = Vector3(-1.45, 0, 0.25 if k3 == 0 else -0.25)
				fo[k3].rotation.x = -0.75
			bones.head.rotation.x = 0.1
			bones.chest.rotation.y = sin(_t * 0.6 + _seed_ph) * 0.3
			return
		"talk":       # conversando: gesticula com a mão
			up[1].rotation = Vector3(-0.55 + sin(_t * 2.6 + _seed_ph) * 0.25, 0, -0.25)
			fo[1].rotation.x = -1.3 + sin(_t * 4.1 + _seed_ph) * 0.35
			up[0].rotation = Vector3(-0.2 + sin(_t * 1.7) * 0.12, 0, 0.12)
			fo[0].rotation.x = -0.6
			bones.head.rotation.y = sin(_t * 0.8 + _seed_ph) * 0.3
			bones.head.rotation.x = sin(_t * 3.3) * 0.05
			return
		"cower":      # agachado com as mãos na cabeça, tremendo
			bones.hips.position.y = 0.55
			for k3 in 2:
				var sg := 1.0 if k3 == 0 else -1.0
				th[k3].rotation = Vector3(-1.55, 0, sg * 0.25)
				sh[k3].rotation.x = 2.3
				up[k3].rotation = Vector3(-2.6 + sin(_t * 22.0) * 0.04, 0, sg * 0.85)
				fo[k3].rotation.x = -2.3
			bones.chest.rotation.x = 0.55
			bones.head.rotation.x = 0.4
			return
		"curl":       # halteres: antebraços sobem e descem alternados, cotovelo junto ao corpo
			for k3 in 2:
				var ph := _t * 3.2 + k3 * PI
				up[k3].rotation = Vector3(-0.15, 0, 0.12 if k3 == 0 else -0.12)
				fo[k3].rotation.x = -0.35 - (0.5 + 0.5 * sin(ph)) * 1.9
			bones.chest.rotation.x = -0.05
			return
		"cheer":      # comemorando, dois braços para cima
			for k3 in 2:
				up[k3].rotation = Vector3(-2.7, 0, -0.5 if k3 == 0 else 0.5)
				fo[k3].rotation.x = -0.3 + sin(_t * 7.0 + k3 * 2.0) * 0.25
			bones.head.rotation.x = -0.2
			return
	if arm_pose == "umbrella":   # segurando o cabo do guarda-chuva na frente do peito
		up[1].rotation = Vector3(-0.45, 0, -0.1)
		fo[1].rotation.x = -1.35
		return
	if arm_pose == "phone":
		up[1].rotation = Vector3(-0.35, 0, -0.75)
		fo[1].rotation.x = -2.35
		up[0].rotation = Vector3(-0.2, 0, 0.1)
		fo[0].rotation.x = -0.4
		bones.head.rotation.z = -0.15
		return
	if hide_gun and arm_pose == "":
		# celular na mão (câmera do celular, 1ª pessoa): arma guardada = braços soltos, sem pose de arma
		return
	if throw_t > 0.0:
		throw_t -= dt
		var tk := clampf(throw_t / 0.5, 0.0, 1.0)
		up[1].rotation.x = lerpf(-2.4, 1.2, 1.0 - tk) if tk < 0.6 else lerpf(-0.3, -2.4, (1.0 - tk) / 0.4)
		fo[1].rotation.x = -0.4
		bones.chest.rotation.y = -0.4 * tk
	elif punch_t > 0.0:
		punch_t -= dt
		var k := sin(clampf(punch_t / 0.3, 0.0, 1.0) * PI)
		bones.chest.rotation.y = (0.4 if punch_kind == 0 else -0.4) * k
		if punch_kind == 3:
			# gancho de baixo para cima (uppercut)
			up[1].rotation = Vector3(-0.4 - 1.6 * k, 0, -0.1)
			fo[1].rotation.x = -1.9 + 0.6 * k
			up[0].rotation = Vector3(-1.1, 0, 0.2)
			fo[0].rotation.x = -1.8
			bones.chest.rotation.x = -0.25 * k
			for i2 in 2:
				th[i2].rotation.x -= 0.35 * k
				sh[i2].rotation.x += 0.5 * k
		elif punch_kind == 4:
			# cruzado lateral (hook)
			up[0].rotation = Vector3(-1.45, 0, 1.2 * k)
			fo[0].rotation.x = -1.5
			fo[0].rotation.y = -0.8 * k
			up[1].rotation = Vector3(-1.1, 0, -0.25)
			fo[1].rotation.x = -1.8
			bones.chest.rotation.y = -0.7 * k
		elif punch_kind == 2:
			th[1].rotation.x = -1.65 * k
			sh[1].rotation.x = 0.15 * (1.0 - k)
			bones.chest.rotation.x = 0.3 * k
			up[0].rotation.x = -0.9
			up[1].rotation.x = -0.9
			fo[0].rotation.x = -1.6
			fo[1].rotation.x = -1.6
		else:
			var a := 1 if punch_kind == 0 else 0
			var o := 1 - a
			up[a].rotation = Vector3(-1.55 * k - (1.0 - k) * 1.1, 0, 0)
			fo[a].rotation.x = -0.1 * k - (1.0 - k) * 1.8
			up[o].rotation = Vector3(-1.1, 0, 0)
			fo[o].rotation.x = -1.8
	elif guard:
		for k2 in 2:
			up[k2].rotation = Vector3(-1.1, 0, 0.25 if k2 == 0 else -0.25)
			fo[k2].rotation.x = -1.9
		bones.chest.rotation.y = 0.15
	elif reload_t > 0.0:
		# recarga: mão de apoio vai até a arma, arma inclinada para o lado
		reload_t -= dt
		var rk := sin(clampf(1.0 - reload_t / maxf(reload_dur, 0.01), 0.0, 1.0) * PI)
		up[1].rotation = Vector3(-0.75, 0, -0.35)
		fo[1].rotation = Vector3(-1.0, 0.5 * rk, 0)
		up[0].rotation = Vector3(-0.55 - 0.35 * rk, 0, 0.55)
		fo[0].rotation.x = -1.3 + sin(_t * 12.0) * 0.12 * rk
		bones.head.rotation.x = 0.35
	elif aiming:
		var ap := aim_pitch
		if gun_kind in ["rifle", "sniper", "smg", "shotgun"]:
			# arma longa no ombro: cotovelo baixo, antebraço na horizontal; mão de apoio no cano
			bones.chest.rotation.y = 0.12
			bones.head.rotation.y = -0.12
			up[1].rotation = Vector3(-0.7 - ap, 0, -0.22)
			fo[1].rotation.x = -0.9
			up[0].rotation = Vector3(-1.25 - ap, 0, 0.5)
			fo[0].rotation.x = -0.25
		elif gun_kind == "rpg":
			# bazuca no ombro
			up[1].rotation = Vector3(-0.35, 0, -0.35)
			fo[1].rotation.x = -1.3
			up[0].rotation = Vector3(-1.1 - ap, 0, 0.45)
			fo[0].rotation.x = -0.4
		else:
			# pistola com as duas mãos, mãos juntas no centro
			up[1].rotation = Vector3(-1.5 - ap, 0, -0.3)
			fo[1].rotation.x = -0.05
			up[0].rotation = Vector3(-1.45 - ap, 0, 0.5)
			fo[0].rotation.x = -0.25
		bones.chest.rotation.x = -ap * 0.35
		bones.head.rotation.x = -ap * 0.4
		if gun and is_instance_valid(gun) and gun_kind in ["rifle", "sniper", "smg", "shotgun", "rpg"]:
			# cano sempre alinhado com a mira (a pose do braço sozinha deixava a arma inclinada)
			gun.global_basis = global_basis * Basis(Vector3.RIGHT, -PI * 0.5 - ap)
	elif gun_kind in ["rifle", "sniper", "smg", "shotgun"]:
		# andando com arma longa: segura na frente do peito (pronto baixo)
		up[1].rotation = Vector3(-0.45, 0, -0.25)
		fo[1].rotation.x = -0.95
		up[0].rotation = Vector3(-0.65, 0, 0.45)
		fo[0].rotation.x = -0.7
	elif gun_kind == "rpg":
		up[1].rotation = Vector3(-0.3, 0, -0.3)
		fo[1].rotation.x = -1.4
		up[0].rotation = Vector3(-0.5, 0, 0.3)
		fo[0].rotation.x = -0.8

var swim_vy := 0.0
var _sp := 1.3
## rastejando de bruços: os braços alcançam à frente e puxam o corpo; as pernas se arrastam
## (uma dobra de vez em quando, a ferida fica esticada)
func _crawl(speed: float, dt: float, th: Array, sh: Array, up: Array, fo: Array) -> void:
	var mv := clampf(speed / 0.5, 0.0, 1.0)
	phase += dt * 2.6 * maxf(mv, 0.15)
	bones.hips.rotation.x = 1.42
	bones.hips.position.y = 0.13
	bones.chest.rotation.x = -0.12
	bones.chest.rotation.z = sin(phase) * 0.1 * mv
	bones.head.rotation.x = -0.85
	for k in 2:
		var a := sin(phase + k * PI)
		up[k].rotation = Vector3(3.5 + a * 0.45 * maxf(mv, 0.2), 0, (0.32 if k == 0 else -0.32))
		fo[k].rotation.x = -0.25 - maxf(0.0, a) * 0.6 * mv
		th[k].rotation.x = 0.04 + (maxf(0.0, -a) * 0.45 * mv if k == 0 else 0.0)
		sh[k].rotation.x = 0.06 + (maxf(0.0, -a) * 0.8 * mv if k == 0 else 0.0)

func _swim(speed: float, dt: float, th: Array, sh: Array, up: Array, fo: Array) -> void:
	var mv := clampf(speed / 2.0, 0.0, 1.0)
	_w = lerpf(_w, mv, minf(1.0, dt * 4.0))
	phase += dt * lerpf(2.2, 6.0, _w)
	if _wr < WR_T:
		_water_recover(dt, th, sh, up, fo)
		return
	# debaixo d'água a inclinação segue a velocidade vertical: descendo = cabeça para baixo,
	# subindo = cabeça para cima, nadando na mesma profundidade = deitado na horizontal
	var pt := 1.3
	if dive:
		pt = 1.5 - clampf(swim_vy / 2.6, -1.0, 1.0) * 0.55
	_sp = lerpf(_sp, pt, minf(1.0, dt * 3.0))
	if _w > 0.25 or (dive and absf(swim_vy) > 0.6):
		# crawl: corpo deitado, braços girando em círculo alternados, pernada curta e rápida
		bones.hips.rotation.x = _sp
		bones.hips.position.y = 0.6
		bones.head.rotation.x = -1.0 + (0.35 if dive else 0.0) + (_sp - 1.3) * 0.5
		bones.chest.rotation.y = sin(phase) * 0.25
		# rolagem do corpo acompanhando a braçada e respiração de lado a cada duas braçadas
		bones.hips.rotation.z = sin(phase) * 0.22
		bones.chest.rotation.z = sin(phase) * 0.18
		if not dive:
			var br := smoothstep(0.55, 0.95, sin(phase * 0.5))
			bones.head.rotation.y = br * 0.9
			bones.head.rotation.x += br * 0.3
		for k in 2:
			var sg := 1.0 if k == 0 else -1.0
			var a := fmod(phase + k * PI, TAU)
			# braçada para FRENTE: o braço passa por cima da cabeça e puxa a água para trás
			up[k].rotation = Vector3(a, 0, sg * 0.15)
			fo[k].rotation.x = -0.25 - maxf(0.0, -sin(a)) * 0.6
			th[k].rotation.x = sin(phase * 3.0 + k * PI) * 0.3
			sh[k].rotation.x = 0.2 + maxf(0.0, sin(phase * 3.0 + k * PI)) * 0.35
	else:
		# boiando: corpo em pé na água, pernas pedalando, braços abrindo e fechando
		# boiando: tronco levemente inclinado, pernas juntas batendo curto (não parece passada),
		# braços abertos na horizontal "remando" para frente e para trás
		bones.hips.rotation.x = 0.35
		bones.hips.position.y = 0.5
		bones.head.rotation.x = -0.3
		var io := _io()
		bones.head.rotation.y = sin(_t * 0.3 + io) * 0.4
		bones.hips.position.y = 0.5 + sin(phase * 1.2) * 0.03
		for k in 2:
			var sg := 1.0 if k == 0 else -1.0
			# pernada "batedeira": cada perna desenha um círculo, defasadas (como quem pedala na água)
			var lp := phase * 2.0 + k * PI
			th[k].rotation = Vector3(-0.5 + sin(lp) * 0.2, 0, sg * (0.22 + cos(lp) * 0.1))
			sh[k].rotation.x = 0.9 + cos(lp) * 0.35
			# mãos "remando" em 8 na superfície
			# (amplitude menor e sem dobrar o antebraço para dentro: antes as mãos se cruzavam na frente)
			up[k].rotation = Vector3(-0.25 + sin(phase * 1.6) * 0.08, sg * (-0.1 + sin(phase * 1.6) * 0.2), sg * 1.2)
			fo[k].rotation.x = -0.15 - maxf(0.0, sin(phase * 3.2 + k)) * 0.12

## caiu na água (ragdoll) e se recompõe: o corpo gira de deitado para em pé, a cabeça sai da água
## puxando ar e os braços varrem para baixo (como quem se empurra para cima), depois volta a boiar
func _water_recover(dt: float, th: Array, sh: Array, up: Array, fo: Array) -> void:
	_wr += dt
	var k := clampf(_wr / WR_T, 0.0, 1.0)
	var a := smoothstep(0.0, 0.55, k)
	var b := smoothstep(0.35, 1.0, k)
	bones.hips.rotation.x = lerpf(1.45 if _wr_down else -1.3, 0.35, a)
	bones.hips.position.y = lerpf(0.25, 0.5, a)
	bones.chest.rotation.x = lerpf(0.4 if _wr_down else -0.3, -0.15, a) + sin(k * PI) * 0.25
	# cabeça: primeiro dentro, depois para cima (respira) e volta ao normal
	bones.head.rotation.x = lerpf(0.4, -0.75, a) + 0.45 * b
	for i in 2:
		var sg := 1.0 if i == 0 else -1.0
		# braços: estendidos acima → varrem para os lados e para baixo → remando
		up[i].rotation = Vector3(lerpf(-2.6, -0.3, a), 0, sg * lerpf(0.5, 1.25, b))
		fo[i].rotation.x = lerpf(-0.2, -0.35, a) - sin(k * PI * 2.0) * 0.4
		# pernas: encolhem e chutam com força
		var kick := sin(k * PI * 3.0 + i * PI)
		th[i].rotation = Vector3(lerpf(-0.9, -0.4, b) + kick * 0.35, 0, sg * 0.15)
		sh[i].rotation.x = lerpf(1.4, 0.8, b) + maxf(0.0, kick) * 0.4

## levantar do chão depois do ragdoll (de costas: senta → ajoelha → em pé; de bruços: empurra → ajoelha → em pé)
const GETUP_T := 1.35
var _gu := 0.0
var _gu_down := false
func start_getup(face_down: bool) -> void:
	pose = "getup"
	_gu = 0.0
	pose_t = 0.0
	_gu_down = face_down

func _getup_pose(k: float, th: Array, sh: Array, up: Array, fo: Array) -> void:
	var e := func(a: float, b: float, x: float) -> float: return smoothstep(a, b, x)
	if k < 0.38:
		var a: float = e.call(0.0, 0.38, k)
		bones.hips.position.y = lerpf(0.16, 0.24, a)
		if _gu_down:
			# de bruços → empurra o chão com os braços e recolhe as pernas
			bones.hips.rotation.x = lerpf(1.45, 0.9, a)
			bones.chest.rotation.x = lerpf(0.0, -0.5, a)
			for i in 2:
				up[i].rotation.x = lerpf(-1.4, -0.6, a)
				fo[i].rotation.x = lerpf(-1.2, -0.2, a)
				th[i].rotation.x = lerpf(0.0, -1.3, a) * (1.0 if i == 0 else 0.6)
				sh[i].rotation.x = lerpf(0.0, 1.9, a)
		else:
			# de costas → senta, mãos apoiadas atrás
			bones.hips.rotation.x = lerpf(-1.45, 0.0, a)
			bones.chest.rotation.x = lerpf(0.0, 0.25, a)
			for i in 2:
				th[i].rotation.x = lerpf(0.0, -1.45, a)
				sh[i].rotation.x = lerpf(0.0, 0.5 + i * 0.6, a)
				up[i].rotation = Vector3(lerpf(0.0, 0.7, a), 0, (0.25 if i == 0 else -0.25) * a)
				fo[i].rotation.x = -0.2 * a
	elif k < 0.7:
		# ajoelhado numa perna, mão no joelho
		var a: float = e.call(0.38, 0.7, k)
		bones.hips.position.y = lerpf(0.24, 0.55, a)
		bones.hips.rotation.x = lerpf(0.9 if _gu_down else 0.0, 0.15, a)
		bones.chest.rotation.x = lerpf(-0.5 if _gu_down else 0.25, 0.45, a)
		th[0].rotation.x = lerpf(-1.3 if _gu_down else -1.45, -1.45, a)
		sh[0].rotation.x = lerpf(1.9 if _gu_down else 0.5, 1.5, a)
		th[1].rotation.x = lerpf(-0.8, 0.05, a)
		sh[1].rotation.x = lerpf(1.9 if _gu_down else 1.1, 1.65, a)
		up[0].rotation.x = -0.9
		fo[0].rotation.x = -0.6
		up[1].rotation.x = lerpf(0.4, -0.3, a)
	else:
		# levanta empurrando o joelho
		var a: float = e.call(0.7, 1.0, k)
		bones.hips.position.y = lerpf(0.55, 0.98, a)
		bones.hips.rotation.x = lerpf(0.15, 0.0, a)
		bones.chest.rotation.x = lerpf(0.45, 0.0, a)
		th[0].rotation.x = lerpf(-1.45, 0.0, a)
		sh[0].rotation.x = lerpf(1.5, 0.0, a)
		th[1].rotation.x = lerpf(0.05, 0.0, a)
		sh[1].rotation.x = lerpf(1.65, 0.0, a)
		up[0].rotation.x = lerpf(-0.9, 0.0, a)
		fo[0].rotation.x = lerpf(-0.6, 0.0, a)

## o ragdoll terminou de bruços? (peito virado para baixo)
func rag_face_down() -> bool:
	if parts.size() > 1 and is_instance_valid(parts[1]):
		return parts[1].global_transform.basis.z.y < 0.0
	return false

## poses especiais (parkour, carregar/arrastar corpo, derrubar, puxar da porta, quebrar vidro, mixa, cobertura)
func _pose(dt: float, th: Array, sh: Array, up: Array, fo: Array) -> void:
	var k := pose_t
	match pose:
		"vault":
			var tuck := sin(k * PI)
			for i in 2:
				th[i].rotation.x = -1.35 * tuck
				sh[i].rotation.x = 1.7 * tuck
				up[i].rotation.x = -0.55 - 0.4 * (1.0 - tuck)
				fo[i].rotation.x = -0.2
			bones.chest.rotation.x = 0.45 * tuck
			bones.hips.rotation.z = 0.25 * tuck
		"climb":
			if k < 0.45:
				for i in 2:
					up[i].rotation = Vector3(-2.9, 0, 0.15 if i == 0 else -0.15)
					fo[i].rotation.x = -0.35
					th[i].rotation.x = -0.25 + sin(_t * 9.0 + i * PI) * 0.25
					sh[i].rotation.x = 0.5
			else:
				var kk := (k - 0.45) / 0.55
				for i in 2:
					up[i].rotation.x = lerpf(-2.9, -0.4, kk)
					fo[i].rotation.x = lerpf(-0.35, -1.4, kk)
				th[1].rotation.x = -1.5 * sin(kk * PI)
				sh[1].rotation.x = 1.6 * sin(kk * PI)
				bones.chest.rotation.x = 0.7 * sin(kk * PI)
		"carry":
			up[1].rotation = Vector3(-2.7, 0, -0.2)
			fo[1].rotation.x = -1.7
			bones.chest.rotation.x = 0.12
			var p := phase
			for i in 2:
				th[i].rotation.x = -sin(p + i * PI) * 0.45 * _w
				sh[i].rotation.x = (0.1 + maxf(0.0, sin(p + i * PI + 1.1)) * 0.7) * _w
			up[0].rotation.x = sin(p) * 0.3 * _w
		"drag":
			bones.chest.rotation.x = 0.6
			bones.hips.position.y = 0.86
			for i in 2:
				up[i].rotation.x = -0.75
				fo[i].rotation.x = -0.25
				th[i].rotation.x = -0.5 - sin(phase + i * PI) * 0.35 * _w
				sh[i].rotation.x = 0.7
		"getup":
			_getup_pose(k, th, sh, up, fo)
		"exit":
			# saindo do carro: começa agachado/encolhido e se levanta
			var ke := 1.0 - k
			for i in 2:
				th[i].rotation.x = -1.2 * ke
				sh[i].rotation.x = 1.4 * ke
				up[i].rotation.x = -0.5 * ke
			bones.hips.position.y = 0.98 - 0.42 * ke
			bones.chest.rotation.x = 0.45 * ke
		"tackle":
			bones.hips.rotation.x = 1.0 * k
			bones.hips.position.y = lerpf(0.98, 0.5, k)
			for i in 2:
				up[i].rotation.x = -2.8 * k
				th[i].rotation.x = 0.5 * k
		"pull":
			var pl := sin(_t * 9.0)
			bones.chest.rotation.x = 0.25 - k * 0.35
			for i in 2:
				up[i].rotation.x = -1.3 + pl * 0.15 + k * 0.6
				fo[i].rotation.x = -0.6 - k * 0.8
			th[0].rotation.x = -0.35
			sh[0].rotation.x = 0.4
		"break":
			var hit := sin(clampf(k * 2.0, 0.0, 1.0) * PI)
			up[1].rotation = Vector3(-1.4 + hit * 0.5, 0, 0.5)
			fo[1].rotation.x = -2.0 + hit * 0.8
			bones.chest.rotation.y = -0.6 * hit
		"lockpick":
			bones.hips.position.y = 0.8
			bones.chest.rotation.x = 0.35
			for i in 2:
				th[i].rotation.x = -0.6
				sh[i].rotation.x = 0.9
				up[i].rotation.x = -1.0
				fo[i].rotation.x = -0.9 + sin(_t * 14.0 + i) * 0.08
		"cover":
			bones.hips.position.y = 0.56
			bones.chest.rotation.x = 0.35
			for i in 2:
				th[i].rotation.x = -1.3
				sh[i].rotation.x = 1.95
				up[i].rotation.x = -0.9
				fo[i].rotation.x = -0.9
		"kick":
			# sentado chutando a porta / quebrando o vidro debaixo d'água
			var kk2 := sin(clampf(k * 3.0, 0.0, 3.0) * PI)
			th[0].rotation.x = -1.45 + kk2 * 0.9
			sh[0].rotation.x = 1.35 - kk2 * 1.3
			th[1].rotation.x = -1.45
			sh[1].rotation.x = 1.35
			up[1].rotation = Vector3(-1.2 + kk2 * 0.4, 0, -0.6)
			fo[1].rotation.x = -1.4
			bones.chest.rotation.x = -0.2
		"carried":
			# jogado no ombro de alguém: corpo dobrado, braços e pernas pendurados
			bones.chest.rotation.x = 1.4
			bones.head.rotation.x = 0.6
			for i in 2:
				up[i].rotation.x = -2.6 + sin(_t * 4.0 + i) * 0.1
				th[i].rotation.x = -0.3
				sh[i].rotation.x = 0.6

var _imp_rb: RigidBody3D = null
var _imp_t := 0.0
var _imp_n := 0
var _imp_prev := Vector3.ZERO
func _impact_tick() -> void:
	_imp_t -= 1.0 / float(Engine.physics_ticks_per_second)
	if _imp_t <= 0.0 or _imp_rb == null or not is_instance_valid(_imp_rb) or _imp_n >= 2:
		if get_tree() and get_tree().physics_frame.is_connected(_impact_tick):
			get_tree().physics_frame.disconnect(_impact_tick)
		return
	var v: Vector3 = _imp_rb.linear_velocity
	# Lote 45: gore de queda — bater no chão muito rápido arranca membros
	var dv := (_imp_prev - v).length()
	if dv > 22.0 and _imp_prev.y < -12.0:
		gore_tear(1 if dv < 30.0 else 2)
	if _imp_prev.length() > 6.0 and dv > 6.0:
		var ex: Array = []
		for pb in parts:
			if is_instance_valid(pb):
				ex.append(pb.get_rid())
		FXW.wall_splat(get_tree().current_scene, _imp_rb.global_position - _imp_prev.normalized() * 0.15, _imp_prev, 1.3, ex, 0.8 + minf(_imp_prev.length(), 20.0) * 0.04)
		_imp_n += 1
	_imp_prev = v

## ---------------------------------------------------------------- gore realista (Lote 45)
var _rbs := {}
var _mu: Node = null
var _torn_list: Array = []
var _cut := {}          # ossos arrancados (e os que vêm depois deles): a pele não segue o pedaço solto
const LIMBS := ["upperL", "upperR", "thighL", "thighR", "foreL", "foreR", "shinL", "shinR", "head"]

func _gore_on() -> bool:
	var sc := get_tree().current_scene if is_inside_tree() else null
	return sc != null and sc.get("gore") == true

## arranca até n membros do corpo em ragdoll (prefer = osso preferido, ex.: o da região do tiro)
func gore_tear(n: int, prefer := "") -> int:
	if not ragdolled or _rbs.is_empty() or not _gore_on():
		return 0
	var done := 0
	if prefer != "" and tear_limb(prefer):
		done += 1
	var pool := LIMBS.duplicate()
	pool.shuffle()
	for l in pool:
		if done >= n:
			break
		# cabeça só em explosão/tiro direto (quem chama com prefer = "head"); aqui é raro
		if l == "head" and randf() < 0.75:
			continue
		if tear_limb(l):
			done += 1
	return done

## solta um osso (e o que vem depois dele) do corpo: junta some, a pele some ali e o pedaço
## vira a cápsula antiga, com jato de sangue e rastro
func tear_limb(n: String) -> bool:
	var rb = _rbs.get(n)
	if rb == null or not is_instance_valid(rb) or rb.has_meta("torn") or n in ["hips", "chest"]:
		return false
	# já arrancado junto com o pai (ex.: antebraço de um braço que já saiu)
	var p := n
	while SK_PARENT.has(p) and SK_PARENT[p] != "":
		p = SK_PARENT[p]
		if p in _torn_list:
			return false
	var j = rb.get_meta("joint") if rb.has_meta("joint") else null
	if j != null and is_instance_valid(j):
		j.queue_free()
	rb.set_meta("torn", true)
	_torn_list.append(n)
	if _mu and is_instance_valid(_mu):
		_mu.parent_of.erase(n)
	var cut := [n]
	var grow := true
	while grow:
		grow = false
		for n2 in SK_PARENT:
			if SK_PARENT[n2] in cut and not n2 in cut:
				cut.append(n2)
				grow = true
	for n2 in cut:
		_cut[n2] = true
		if skinned and _skel and is_instance_valid(_skel) and _bidx.has(n2):
			_skel.set_bone_pose_scale(_bidx[n2], Vector3.ONE * 0.001)
		var r2 = _rbs.get(n2)
		if r2 != null and is_instance_valid(r2):
			for ch in r2.get_children():
				if ch is MeshInstance3D and ch.has_meta("classic"):
					ch.visible = true
	var sc := get_tree().current_scene
	FXW.blood_burst(sc, rb.global_position, Vector3.UP + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5)), 36)
	FXW.blood_trail(rb)
	rb.apply_central_impulse(Vector3(randf_range(-1, 1), randf_range(0.6, 1.6), randf_range(-1, 1)) * rb.mass * 2.5)
	return true

## Ragdoll físico: cada osso vira um corpo rígido ligado por juntas com limites.
## gore = arranca um membro se o impacto for forte.
func ragdoll(impulse: Vector3, ignore: PhysicsBody3D = null, gore := false) -> Array:
	if ragdolled:
		return []
	ragdolled = true
	if _proxy:
		_proxy.visible = false
	# o corpo em queda não tem LOD (antes sumia a >22 m: caindo do prédio só aparecia já no chão)
	for b0 in bones.values():
		for c0 in b0.get_children():
			if c0 is MeshInstance3D:
				c0.visibility_range_end = 0.0
	var world := get_tree().current_scene
	# atropelado: o corpo começa FORA da caixa do veículo (na frente/atrás/do lado mais perto) e a
	# exceção de colisão com o carro só dura um instante — antes durava para sempre e o corpo
	# atravessava a lataria
	if ignore != null and ignore.get("body_size") != null:
		var ihs: Vector3 = ignore.body_size * 0.5
		var iinv: Transform3D = ignore.global_transform.affine_inverse()
		var ilp: Vector3 = iinv * (global_position + Vector3(0, 0.9, 0))
		if absf(ilp.z) / maxf(0.1, ihs.z) >= absf(ilp.x) / maxf(0.1, ihs.x):
			ilp.z = signf(ilp.z if ilp.z != 0.0 else 1.0) * (ihs.z + 0.35)
		else:
			ilp.x = signf(ilp.x if ilp.x != 0.0 else 1.0) * (ihs.x + 0.3)
		var ng: Vector3 = ignore.global_transform * ilp - Vector3(0, 0.9, 0)
		global_position = Vector3(ng.x, global_position.y, ng.z)
	var rbs := {}
	var order := ["hips", "chest", "head", "thighL", "thighR", "shinL", "shinR", "upperL", "upperR", "foreL", "foreR"]
	var parent_of := {"chest": "hips", "head": "chest", "thighL": "hips", "thighR": "hips", "shinL": "thighL", "shinR": "thighR", "upperL": "chest", "upperR": "chest", "foreL": "upperL", "foreR": "upperR"}
	for n in order:
		var b: Node3D = bones[n]
		var sp: Dictionary = spec[n]
		var rb := RigidBody3D.new()
		rb.continuous_cd = true         # queda alta não atravessa o chão
		rb.mass = sp.mass
		rb.linear_damp = 0.1
		rb.angular_damp = 1.5
		rb.collision_layer = 4
		rb.collision_mask = 1
		world.add_child(rb)
		rb.add_to_group("tmp")
		rb.global_transform = b.global_transform
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = sp.rad
		cap.height = maxf(sp.len, sp.rad * 2.0 + 0.01)
		cs.shape = cap
		var down := -1.0 if not (n in ["chest", "head", "hips"]) else 1.0
		cs.position = Vector3(0, down * sp.len * 0.5, 0) if n != "hips" else Vector3(0, 0.02, 0)
		rb.add_child(cs)
		for c in b.get_children():
			if c is MeshInstance3D:
				var gx: Transform3D = c.global_transform
				b.remove_child(c)
				rb.add_child(c)
				c.global_transform = gx
		if ignore:
			rb.add_collision_exception_with(ignore)
			var ig: PhysicsBody3D = ignore
			get_tree().create_timer(0.18).timeout.connect(func():
				if is_instance_valid(rb) and is_instance_valid(ig):
					rb.remove_collision_exception_with(ig))
		rbs[n] = rb
	var torn := ""
	if gore and impulse.length() > 13.0:
		torn = ["upperL", "upperR", "thighL", "thighR", "head"][randi() % 5]
	for n in parent_of:
		if n == torn:
			continue
		# PinJoint3D (articulação esférica) é a junta mais estável na física padrão do Godot
		var j := PinJoint3D.new()
		world.add_child(j)
		j.global_position = bones[n].global_position
		j.set_param(PinJoint3D.PARAM_BIAS, 0.6)
		j.set_param(PinJoint3D.PARAM_DAMPING, 1.0)
		j.node_a = rbs[parent_of[n]].get_path()
		j.node_b = rbs[n].get_path()
		rbs[n].set_meta("joint", j)
		# a junta vai embora junto com a peça (antes ficavam soltas na cena para sempre)
		j.add_to_group("tmp")
		rbs[n].tree_exiting.connect(func(): if is_instance_valid(j): j.queue_free())
	for n in rbs:
		var rb: RigidBody3D = rbs[n]
		var k := 1.0 if n in ["hips", "chest"] else 0.7
		rb.linear_velocity = impulse * k + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		rb.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4))
	parts = []
	for n in RAG_ORDER:
		parts.append(rbs[n])
	if skinned and _skel and is_instance_valid(_skel):
		# a pele vai junto com o quadril (o resto segue os corpos rígidos em _process); membro
		# arrancado: some da pele e a peça antiga (cápsula) aparece no pedaço solto
		var gx := _skel.global_transform
		remove_child(_skel)
		rbs["hips"].add_child(_skel)
		_skel.global_transform = gx
		_skin_mi.visibility_range_end = 0.0
		if torn != "":
			var cut := [torn]
			for n2 in SK_PARENT:
				if SK_PARENT[n2] == torn:
					cut.append(n2)
					for n3 in SK_PARENT:
						if SK_PARENT[n3] == n2:
							cut.append(n3)
			for n2 in cut:
				_cut[n2] = true
				_skel.set_bone_pose_scale(_bidx[n2], Vector3.ONE * 0.001)
				for ch in rbs[n2].get_children():
					if ch is MeshInstance3D and ch.has_meta("classic"):
						ch.visible = true
	visible = false
	# músculos (ragdoll ativo) + boiar na água
	var mu = preload("res://scripts/ragmuscle.gd").new()
	mu.alive = rag_alive
	mu.body_ref = self
	mu.world2 = world.get("world2")
	for n in rbs:
		mu.parts[n] = rbs[n]
		var sp: Dictionary = spec[n]
		mu.inertia[n] = rbs[n].mass * (sp.len * sp.len / 12.0 + sp.rad * sp.rad * 0.25) + 0.01
	for n in parent_of:
		if n == torn:
			continue
		mu.parent_of[n] = parent_of[n]
		mu.rel0[n] = (bones[parent_of[n]].global_basis.inverse() * bones[n].global_basis).orthonormalized()
	world.add_child(mu)
	mu.add_to_group("tmp")
	_rbs = rbs
	_mu = mu
	_torn_list = [] if torn == "" else [torn]
	rag_alive = false
	# corpo que bate forte numa parede/chão deixa sangue nela
	_imp_rb = rbs.get("chest")
	_imp_t = 8.0
	_imp_n = 0
	_imp_prev = impulse
	if not get_tree().physics_frame.is_connected(_impact_tick):
		get_tree().physics_frame.connect(_impact_tick)
	return [rbs, torn]

## ferimento visível na parte do corpo (tiro, queda, explosão): mancha de sangue presa ao osso
## (no ragdoll, ao corpo rígido daquele osso); wound_data guarda tudo para o corpo novo ao levantar
## morte por tiro: corpo pesado que CAI (não voa). `push` = força da arma (espingarda maior);
## tiro na cabeça joga cabeça/tronco para trás e as pernas cedem no lugar; sangue para todo lado
static func shot_push(weapon: String) -> float:
	return {"shotgun": 3.6, "rifle": 2.3, "sniper": 2.8, "smg": 1.8}.get(weapon, 1.7)

func shot_physics(hd: Vector3, push: float, zone: String) -> void:
	var head_k := {"head": 1.7, "chest": 1.0, "upperL": 0.8, "upperR": 0.8, "foreL": 0.7, "foreR": 0.7, "hips": 0.25}
	var body_k := {"head": 0.9, "chest": 1.0, "upperL": 0.75, "upperR": 0.75, "foreL": 0.6, "foreR": 0.6, "hips": 0.55}
	var kk: Dictionary = head_k if zone == "head" else body_k
	for i in mini(parts.size(), RAG_ORDER.size()):
		var p2: RigidBody3D = parts[i]
		if not is_instance_valid(p2):
			continue
		var n: String = RAG_ORDER[i]
		p2.mass *= 1.7
		p2.gravity_scale = 1.35
		p2.linear_damp = 0.5
		p2.angular_damp = 4.0
		p2.angular_velocity *= 0.12
		p2.linear_velocity = hd * push * kk.get(n, 0.05) + Vector3(0, -0.4, 0)
	if zone == "head" and parts.size() > 2 and is_instance_valid(parts[2]):
		var hp0: Vector3 = parts[2].global_position
		var w := get_tree().current_scene
		for k in 5:
			var a := randf() * TAU
			FXW.blood_burst(w, hp0, (hd + Vector3(cos(a), randf_range(0.2, 0.9), sin(a)) * 0.8).normalized(), 18)
		for k in 4:
			FXW.splat(w, hp0 + hd * randf_range(0.6, 2.4) + Vector3(randf_range(-0.9, 0.9), 0, randf_range(-0.9, 0.9)), randf_range(0.5, 1.1))
		FXW.wall_splat(w, hp0, hd, 4.0, [], 1.4)

const RAG_ORDER := ["hips", "chest", "head", "thighL", "thighR", "shinL", "shinR", "upperL", "upperR", "foreL", "foreR"]
var wounds := 0
var wound_data: Array = []     # [{bn, xf (local ao osso), big}]
func _wound_host(bn: String) -> Node3D:
	if ragdolled:
		var i := RAG_ORDER.find(bn)
		if i >= 0 and i < parts.size() and is_instance_valid(parts[i]):
			return parts[i]
		return null
	return bones.get(bn)

func add_wound(zone: String, dir: Vector3, big := false) -> void:
	if wounds >= 14 or not FXW.blood_on:
		return
	var opts: Array = {"head": ["head"], "torso": ["chest", "chest", "hips"], "leg": ["thighL", "thighR", "shinL", "shinR"], "arm": ["upperL", "upperR", "foreL", "foreR"], "any": ["chest", "hips", "thighL", "thighR", "upperL", "upperR", "head", "shinL", "foreR"]}.get(zone, ["chest"])
	var bn: String = opts[randi() % opts.size()]
	if not spec.has(bn):
		return
	var host := _wound_host(bn)
	if host == null:
		return
	var sp: Dictionary = spec[bn]
	var down := -1.0 if not (bn in ["chest", "head", "hips"]) else 1.0
	var along: float = sp.len * randf_range(0.25, 0.75) * down
	var center: Vector3 = host.global_transform * Vector3(0, along, 0)
	var out := -dir
	out.y *= 0.3
	if out.length() < 0.1:
		out = host.global_transform.basis.z
	out = out.normalized()
	var surf: Vector3 = center + out * float(sp.rad) * 0.92
	FXW.wound(host, surf, out, 0.07 if not big else 0.12)
	var w: Node3D = host.get_child(host.get_child_count() - 1)
	wound_data.append({"bn": bn, "xf": host.global_transform.affine_inverse() * w.global_transform})
	wounds += 1

## recria os ferimentos num corpo novo (levantou do ragdoll / trocou de roupa)
func apply_wounds(data: Array) -> void:
	for d in data:
		var host := _wound_host(d.bn)
		if host == null:
			continue
		FXW.wound(host, Vector3.ZERO, Vector3.FORWARD)
		var w: Node3D = host.get_child(host.get_child_count() - 1)
		w.transform = d.xf
		wound_data.append(d)
		wounds += 1
