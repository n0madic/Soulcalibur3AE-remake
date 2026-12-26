class_name FxTask
extends RefCounted
## A task of the effect groups (CommandFx).  sc3_task_run (B03 0x128500) runs a new task's init (its class's +0xc) and its first
## update (+0x14) in one pass, a pass reaches the tasks made in it, and a task that ends (`dead`, the task's +0x25) in its
## update leaves without a draw [C code].

var dead := false
var started := false
var serial := 0                           # +0x34, the manager's count of tasks made (sc3_task_create): the port's counts CommandFx's alone


func start(_host: CommandFx) -> void:
	pass


func step(_host: CommandFx, _dt: float) -> void:
	pass


## Its class's +0x1c: the task's end, also by a clear of its group.
func stop(_host: CommandFx) -> void:
	pass


func draw(_out: FxDraw) -> void:
	pass
