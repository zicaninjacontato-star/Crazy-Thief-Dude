extends Node3D
## Lote 45: aviões e helicópteros passando sobre o mapa de vez em quando (só cenário: sem física,
## sem IA). Um por vez; atravessam o mapa em linha reta a 120–220 m e somem do outro lado.

const M := preload("res://scripts/mats.gd")

var main: Node3D
var rng := RandomNumberGenerator.new()
var _t := 40.0
var craft: Node3D = null
var _vel := Vector3.ZERO
var _rot: Node3D = null
var _life := 0.0
var kind := ""

func setup(m: Node3D) -> void:
	main = m
	rng.seed = 4545
	_t = rng.randf_range(25.0, 60.0)

func _process(dt: float) -> void:
	if main == null:
		return
	if craft != null and not is_instance_valid(craft):
		craft = null
		_rot = null
	if craft != null:
		_life -= dt
		craft.global_position += _vel * dt
		if _rot:
			_rot.rotate_y(dt * 28.0)
		if _life <= 0.0:
			craft.queue_free()
			craft = null
			_rot = null
		return
	_t -= dt
	if _t > 0.0:
		return
	_t = rng.randf_range(70.0, 160.0)
	spawn(rng.randf() < 0.55)

## plane = true: avião (alto e rápido); false: helicóptero (mais baixo e devagar)
func spawn(plane: bool) -> void:
	if craft != null and is_instance_valid(craft):
		craft.queue_free()
	var pp: Vector3 = main.player.global_position
	var a := rng.randf() * TAU
	var d := Vector3(cos(a), 0, sin(a))
	var side := Vector3(-d.z, 0, d.x) * rng.randf_range(-160.0, 160.0)
	var spd := rng.randf_range(55.0, 75.0) if plane else rng.randf_range(24.0, 34.0)
	var alt := rng.randf_range(160.0, 230.0) if plane else rng.randf_range(90.0, 140.0)
	var half := 1300.0
	craft = Node3D.new()
	craft.add_to_group("tmp")
	main.add_child(craft)
	kind = "plane" if plane else "heli"
	if plane:
		_build_plane(craft)
	else:
		_build_heli(craft)
	craft.global_position = Vector3(pp.x, alt, pp.z) - d * half + side
	craft.look_at(craft.global_position + d, Vector3.UP)
	craft.rotate_object_local(Vector3.UP, PI)       # modelos olham para +Z
	_vel = d * spd
	_life = half * 2.0 / spd
	if main.audio:
		var p3 = main.audio.attach_loop(craft, "jet_loop" if plane else "rotor_loop", 6.0 if plane else 4.0, 900.0)
		if p3:
			p3.unit_size = 80.0 if plane else 50.0

func _box(parent: Node3D, size: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = M.plain(col, 0.6)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _build_plane(n: Node3D) -> void:
	var white := Color(0.92, 0.93, 0.95)
	var tail: Color = [Color(0.85, 0.15, 0.15), Color(0.1, 0.35, 0.8), Color(0.95, 0.6, 0.1)][rng.randi() % 3]
	_box(n, Vector3(3.6, 3.6, 34.0), Vector3.ZERO, white)                     # fuselagem
	_box(n, Vector3(2.6, 2.6, 4.0), Vector3(0, -0.2, 18.5), white)            # nariz
	_box(n, Vector3(34.0, 0.5, 5.5), Vector3(0, -0.6, 1.0), white)            # asas
	_box(n, Vector3(12.0, 0.4, 3.0), Vector3(0, 0.4, -15.5), white)           # estabilizador
	_box(n, Vector3(0.5, 6.0, 4.0), Vector3(0, 3.6, -15.0), tail)             # leme
	for sx in [-1.0, 1.0]:
		_box(n, Vector3(1.6, 1.6, 4.0), Vector3(7.0 * sx, -1.6, 2.0), Color(0.5, 0.5, 0.55))   # turbinas
	_box(n, Vector3(3.7, 0.6, 26.0), Vector3(0, 0.6, 0.5), tail).position.y = 0.4

func _build_heli(n: Node3D) -> void:
	var col: Color = [Color(0.9, 0.9, 0.92), Color(0.15, 0.2, 0.35), Color(0.8, 0.12, 0.1), Color(0.95, 0.75, 0.1)][rng.randi() % 4]
	_box(n, Vector3(2.2, 2.2, 4.6), Vector3.ZERO, col)
	_box(n, Vector3(0.5, 0.5, 5.5), Vector3(0, 0.4, -4.8), col)
	_box(n, Vector3(0.2, 1.6, 0.9), Vector3(0, 1.0, -7.4), col)
	_box(n, Vector3(1.9, 1.0, 1.6), Vector3(0, 0.3, 1.9), Color(0.2, 0.3, 0.38))    # vidro
	for sx in [-1.0, 1.0]:
		_box(n, Vector3(0.12, 0.12, 3.6), Vector3(0.8 * sx, -1.4, 0.2), Color(0.15, 0.15, 0.15))
	_rot = Node3D.new()
	_rot.position = Vector3(0, 1.35, 0)
	n.add_child(_rot)
	_box(_rot, Vector3(0.3, 0.08, 10.0), Vector3.ZERO, Color(0.12, 0.12, 0.12))
	_box(_rot, Vector3(10.0, 0.08, 0.3), Vector3.ZERO, Color(0.12, 0.12, 0.12))
