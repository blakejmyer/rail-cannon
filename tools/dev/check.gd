extends Node
## Loads every script so that a mistake in any of them is printed.
## godot --headless res://tools/dev/check.tscn


func _ready() -> void:
	var bad := 0
	for dir: String in ["res://src", "res://src/core", "res://src/input", "res://src/sim", "res://src/ui", "res://src/view", "res://src/audio"]:
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for f in d.get_files():
			if f.ends_with(".gd"):
				var s: Script = load(dir + "/" + f)
				if s == null or not s.can_instantiate():
					print("BAD ", dir, "/", f)
					bad += 1
	print("checked, ", bad, " bad")
	get_tree().quit(1 if bad > 0 else 0)
