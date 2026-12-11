extends Node
## Counts CPUParticles3D nodes while Particles.server.luau runs.

func _ready() -> void:
	var marks := [[0.4, "created"], [0.65, "burst"], [0.95, "attachment"], [1.25, "changed"], [1.55, "destroyed"], [4.6, "done"]]
	var last := 0.0
	for m in marks:
		await get_tree().create_timer(m[0] - last).timeout
		last = m[0]
		report(m[1])
	get_tree().quit()

func _process(_d: float) -> void:
	pass

func report(tag: String) -> void:
	var nodes := get_tree().root.find_children("*", "CPUParticles3D", true, false)
	var desc := []
	for n in nodes:
		var p := n as CPUParticles3D
		desc.append("%d/%s/%s" % [p.amount, "on" if p.emitting else "off", "shot" if p.one_shot else "loop"])
	print("PARTICLES nodes@", tag, " ", nodes.size(), " ", desc)
