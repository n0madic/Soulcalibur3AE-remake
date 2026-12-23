class_name ModelLights
extends RefCounted
## The lights the load of a fighter's model makes as tasks under it (docs/formats/root-a4.md 4.1 "The lights of tasks"): Abyss's
## (AbyssLights) and Inferno's (InfernoLights).  They live as long as the model; `step` runs once a tick from StageLights.tasks.

var shades: Array = []                     # StageLights.Held, in the tasks' order


func step(_lights: StageLights) -> void:
	pass


## The model unloaded: the lights off the list (FUN_00165e58, FUN_002f05e8).
func end(lights: StageLights) -> void:
	for s: StageLights.Held in shades:
		lights.drop(s)
	shades.clear()
	lights.tasks.erase(self)
