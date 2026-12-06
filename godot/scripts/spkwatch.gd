extends Node
## depuração (SPIKEGDB=1): uma thread vigia o quadro; se travar >600 ms tira a pilha do processo com gdb
var beat := 0
var _th: Thread
var _run := true
func _ready() -> void:
	_th = Thread.new()
	_th.start(_watch)
func _process(_d: float) -> void:
	beat = Time.get_ticks_msec()
func _physics_process(_d: float) -> void:
	beat = Time.get_ticks_msec()
func _watch() -> void:
	var done := 0
	while _run and done < 3:
		OS.delay_msec(100)
		if beat > 0 and Time.get_ticks_msec() - beat > 600:
			var out := []
			OS.execute("gdb", ["-p", str(OS.get_process_id()), "-batch", "-ex", "thread apply all bt 40"], out, true)
			print("GDBSTACK_BEGIN\n", "".join(out), "\nGDBSTACK_END")
			done += 1
			while Time.get_ticks_msec() - beat > 600:
				OS.delay_msec(50)
