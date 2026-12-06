extends Node
## depuração (SPIKE=ms): marca o início/fim de _process e _physics_process de todos os nós
## (prioridade -1000 = roda antes de todos; 1000 = depois) para achar onde um quadro lento gasta o tempo
var last := true
var stamps := {}
func _process(_dt: float) -> void:
	if not last:
		stamps["p0prev"] = stamps.get("p0", 0)
	stamps["p" + ("1" if last else "0")] = Time.get_ticks_usec()
	if last: call_deferred("_st", "d")
func _ready() -> void:
	if last:
		RenderingServer.frame_pre_draw.connect(func(): _st("r0"))
		RenderingServer.frame_post_draw.connect(func(): _st("r1"))
		get_tree().physics_frame.connect(func(): _st("pf"))
func _st(k: String) -> void:
	stamps[k] = Time.get_ticks_usec()
func _physics_process(_dt: float) -> void:
	var k := "f" + ("1" if last else "0")
	var now := Time.get_ticks_usec()
	# vários passos de física no mesmo quadro: guarda o primeiro início e o último fim
	if not last and stamps.has("f0") and now - stamps["f0"] < 4000 and stamps.get("f0n", 0) > 0:
		stamps["f0n"] += 1
		return
	stamps[k] = now
	if not last: stamps["f0n"] = 1
