extends RefCounted
## Armas: dados, modelo na mão e efeitos de tiro (clarão, rastro, faísca no impacto).

const M := preload("res://scripts/mats.gd")

const DATA := {
	"fist": {"name": "SOCO", "dmg": 34.0, "rate": 0.45, "range": 1.7, "auto": false, "spread": 0.0},
	"pistol": {"name": "PISTOLA", "dmg": 42.0, "rate": 0.32, "range": 45.0, "auto": false, "spread": 0.02, "mag": 60},
	"smg": {"name": "SUBMETRALHADORA", "dmg": 19.0, "rate": 0.085, "range": 38.0, "auto": true, "spread": 0.05, "mag": 240},
	"shotgun": {"name": "ESPINGARDA", "dmg": 22.0, "rate": 0.9, "range": 18.0, "auto": false, "spread": 0.09, "pellets": 7, "mag": 30},
	"rifle": {"name": "FUZIL", "dmg": 30.0, "rate": 0.11, "range": 60.0, "auto": true, "spread": 0.03, "mag": 180},
	"sniper": {"name": "SNIPER", "dmg": 160.0, "rate": 1.3, "range": 140.0, "auto": false, "spread": 0.0, "mag": 20},
	"rpg": {"name": "BAZUCA", "dmg": 200.0, "rate": 1.6, "range": 120.0, "auto": false, "spread": 0.0, "mag": 6, "rocket": true},
	"grenade": {"name": "GRANADA", "dmg": 180.0, "rate": 1.0, "range": 30.0, "auto": false, "spread": 0.0, "mag": 8, "throw": true},
	"harpoon": {"name": "ARPÃO", "dmg": 140.0, "rate": 1.1, "range": 26.0, "auto": false, "spread": 0.0, "mag": 10, "water": true},
}
const ORDER := ["fist", "pistol", "smg", "shotgun", "rifle", "sniper", "rpg", "grenade", "harpoon"]
const ICON := {"fist": "👊", "pistol": "🔫", "smg": "SMG", "shotgun": "ESP", "rifle": "FZL", "sniper": "SNP", "rpg": "RPG", "grenade": "GRN", "harpoon": "ARP"}

# ---------------------------------------------------------------- personalização (AMMU★NATION)
const SKINS := ["Padrão", "Camuflado", "Ouro", "Tigre", "Neon", "Carbono", "Cromado"]
const COLORS := [["Preto", Color(0.08, 0.08, 0.09)], ["Grafite", Color(0.25, 0.26, 0.28)], ["Areia", Color(0.62, 0.52, 0.36)], ["Verde oliva", Color(0.24, 0.29, 0.16)],
	["Vermelho", Color(0.55, 0.06, 0.06)], ["Azul", Color(0.08, 0.18, 0.5)], ["Branco", Color(0.85, 0.85, 0.86)], ["Rosa", Color(0.85, 0.35, 0.6)]]
## o que cada arma aceita
const MOD_OK := {"scope": ["smg", "rifle", "sniper"], "sil": ["pistol", "smg", "rifle", "sniper"], "mag": ["pistol", "smg", "shotgun", "rifle", "sniper"],
	"color": ["pistol", "smg", "shotgun", "rifle", "sniper", "rpg"], "skin": ["pistol", "smg", "shotgun", "rifle", "sniper", "rpg"]}
const MOD_PRICE := {"color": 250, "skin": 900, "scope": 1500, "sil": 2200, "mag": 1200}
const MOD_NAME := {"color": "Cor", "skin": "Pintura especial", "scope": "Mira telescópica", "sil": "Silenciador", "mag": "Pente estendido"}
static var _skin_mats := {}

static func mod_ok(kind: String, m: String) -> bool:
	return MOD_OK.get(m, []).has(kind)

## material da pintura especial (textura gerada uma vez)
static func skin_mat(i: int) -> Material:
	if _skin_mats.has(i):
		return _skin_mats[i]
	var m := StandardMaterial3D.new()
	if i == 2:
		m.albedo_color = Color(0.95, 0.72, 0.2)
		m.metallic = 1.0
		m.roughness = 0.22
	elif i == 6:
		m.albedo_color = Color(0.85, 0.87, 0.9)
		m.metallic = 1.0
		m.roughness = 0.08
	else:
		var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + i
		var blobs := []
		for k in 14:
			blobs.append([Vector2(rng.randf() * 32, rng.randf() * 32), rng.randf_range(3.0, 7.0), k % 3])
		for y in 32:
			for x in 32:
				var c := Color(0.1, 0.1, 0.1)
				match i:
					1:      # camuflado: manchas verde/marrom/bege
						c = Color(0.3, 0.36, 0.2)
						for b in blobs:
							var d := minf((Vector2(x, y) - b[0]).length(), (Vector2(x + 32, y) - b[0]).length())
							if d < b[1]:
								c = [Color(0.2, 0.24, 0.13), Color(0.4, 0.3, 0.18), Color(0.55, 0.5, 0.36)][b[2]]
					3:      # tigre: laranja com listras pretas onduladas
						var w := sin((x + sin(y * 0.6) * 3.0) * 0.55)
						c = Color(0.95, 0.5, 0.08) if w < 0.55 else Color(0.05, 0.04, 0.03)
					4:      # neon: escuro com listras ciano
						c = Color(0.05, 0.05, 0.08) if (x + y) % 8 > 1 else Color(0.1, 0.95, 1.0)
					5:      # carbono: trama xadrez fina
						c = Color(0.12, 0.12, 0.13) if ((x / 2) + (y / 2)) % 2 == 0 else Color(0.2, 0.2, 0.22)
				img.set_pixel(x, y, c)
		m.albedo_texture = ImageTexture.create_from_image(img)
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(5, 5, 5)
		m.roughness = 0.45
		m.metallic = 0.3
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		if i == 4:
			m.emission_enabled = true
			m.emission_texture = m.albedo_texture
			m.emission = Color(0, 0, 0)
			m.emission_energy_multiplier = 1.6
	_skin_mats[i] = m
	return m

## arma com as peças compradas: cor/pintura no corpo, mira em cima, silenciador no cano, pente maior
static func gun_mesh(kind: String, mods := {}) -> Node3D:
	var root := Node3D.new()
	if kind == "fist":
		return root
	var dark: Material = M.plain(Color(0.08, 0.08, 0.09), 0.35, 0.8)
	if int(mods.get("skin", 0)) > 0:
		dark = skin_mat(int(mods.skin))
	elif str(mods.get("color", "")) != "":
		dark = M.plain(Color.html(str(mods.color)), 0.35, 0.75)
	var grip := M.plain(Color(0.12, 0.1, 0.09), 0.7)
	if kind == "grenade":
		var g := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.06
		sm.height = 0.13
		g.mesh = sm
		g.material_override = M.plain(Color(0.22, 0.28, 0.15), 0.6)
		g.position = Vector3(0, -0.04, 0.02)
		root.add_child(g)
		return root
	if kind == "rpg":
		var tube: Material = dark if not mods.is_empty() else M.plain(Color(0.25, 0.3, 0.18), 0.6)
		_b(root, Vector3(0.12, 1.05, 0.12), Vector3(0, -0.1, 0.0), tube)
		_b(root, Vector3(0.18, 0.2, 0.18), Vector3(0, -0.66, 0.0), M.plain(Color(0.3, 0.32, 0.2), 0.6))
		_b(root, Vector3(0.04, 0.05, 0.14), Vector3(0, 0.02, -0.06), grip)
		return root
	if kind == "harpoon":
		_b(root, Vector3(0.07, 0.6, 0.08), Vector3(0, -0.24, 0.02), M.plain(Color(0.9, 0.75, 0.15), 0.5))
		_b(root, Vector3(0.015, 0.95, 0.015), Vector3(0, -0.5, 0.07), M.plain(Color(0.8, 0.82, 0.85), 0.2, 0.9))
		_b(root, Vector3(0.05, 0.06, 0.05), Vector3(0, -0.98, 0.07), M.plain(Color(0.8, 0.82, 0.85), 0.2, 0.9))
		_b(root, Vector3(0.04, 0.05, 0.12), Vector3(0, 0.02, -0.04), grip)
		return root
	var length := 0.22 if kind == "pistol" else (0.42 if kind == "smg" else (0.85 if kind in ["rifle", "sniper"] else 0.75))
	if kind == "rifle":
		_b(root, Vector3(0.045, 0.06, 0.18), Vector3(0, -0.2, -0.08), dark)
		_b(root, Vector3(0.05, 0.26, 0.08), Vector3(0, 0.22, 0.0), M.plain(Color(0.4, 0.25, 0.12), 0.6))
	if kind == "sniper":
		_b(root, Vector3(0.05, 0.28, 0.06), Vector3(0, -0.1, 0.07), dark)
		_b(root, Vector3(0.05, 0.3, 0.08), Vector3(0, 0.24, 0.0), M.plain(Color(0.25, 0.27, 0.2), 0.6))
	_b(root, Vector3(0.045, length, 0.07), Vector3(0, -length * 0.5 + 0.06, 0.03), dark)
	_b(root, Vector3(0.04, 0.05, 0.12), Vector3(0, 0.02, -0.04), grip)
	if kind == "smg":
		_b(root, Vector3(0.035, 0.05, 0.16), Vector3(0, -0.12, -0.06), dark)
	if kind == "shotgun":
		_b(root, Vector3(0.05, 0.3, 0.06), Vector3(0, 0.2, 0.0), M.plain(Color(0.35, 0.22, 0.12), 0.6))
	var metal := M.plain(Color(0.06, 0.06, 0.07), 0.3, 0.9)
	# mira telescópica: tubo em cima com lentes nas pontas
	if mods.get("scope", false) and mod_ok(kind, "scope"):
		var sl: float = 0.26 if kind != "smg" else 0.18
		_b(root, Vector3(0.05, sl, 0.05), Vector3(0, -0.12, 0.115), metal)
		_b(root, Vector3(0.065, 0.04, 0.065), Vector3(0, -0.12 - sl * 0.5, 0.115), metal)
		_b(root, Vector3(0.065, 0.04, 0.065), Vector3(0, -0.12 + sl * 0.5, 0.115), metal)
		_b(root, Vector3(0.02, 0.05, 0.04), Vector3(0, -0.12, 0.08), metal)
		_b(root, Vector3(0.04, 0.005, 0.04), Vector3(0, -0.12 - sl * 0.5 - 0.022, 0.115), M.emissive(Color(0.3, 0.6, 1.0), 1.2))
	# silenciador: cilindro grosso na ponta do cano
	if mods.get("sil", false) and mod_ok(kind, "sil"):
		_b(root, Vector3(0.06, 0.2, 0.06), Vector3(0, -length + 0.06 - 0.1, 0.03), metal)
	# pente estendido: carregador mais comprido para baixo/para trás do cabo
	if mods.get("mag", false) and mod_ok(kind, "mag"):
		if kind == "pistol":
			_b(root, Vector3(0.036, 0.04, 0.1), Vector3(0, 0.02, -0.14), metal)
		else:
			_b(root, Vector3(0.04, 0.07, 0.24), Vector3(0, -0.14 if kind != "shotgun" else -0.3, -0.13), metal)
	return root

static func _b(p: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(mi)

static func tracer(world: Node, a: Vector3, b: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var d := a.distance_to(b)
	bm.size = Vector3(0.025, 0.025, d)
	mi.mesh = bm
	mi.material_override = M.emissive(Color(1.0, 0.85, 0.45), 4.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = (a + b) * 0.5
	if d > 0.01:
		mi.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)
	mi.get_tree().create_timer(0.05).timeout.connect(mi.queue_free)
	# clarão na boca do cano
	var f := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.09
	s.height = 0.18
	s.radial_segments = 8
	s.rings = 4
	f.mesh = s
	f.material_override = M.emissive(Color(1.0, 0.75, 0.3), 6.0)
	world.add_child(f)
	f.global_position = a
	f.get_tree().create_timer(0.04).timeout.connect(f.queue_free)
