extends Node
## Recording only: draws the 3D view from frame --from on, so several processes can each film their piece of the very same ride.
var from := 0
var n := 0
func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--from="):
			from = int(a.substr(7))
	if from > 0:
		get_viewport().disable_3d = true
func _process(_d: float) -> void:
	n += 1
	if n == from:
		get_viewport().disable_3d = false
