extends Camera3D
## Angled top-down camera that smoothly follows a target from a fixed offset.
## The viewing angle never changes, so "up" on the keyboard is always "up" on screen.
## Call shake() for impact feedback.

@export var target_path: NodePath
## Where the camera sits relative to the target (meters).
@export var offset: Vector3 = Vector3(0.0, 12.0, 8.5)
## Higher = snappier follow.
@export var follow_sharpness: float = 7.0
## How fast shake fades out (per second).
@export var shake_decay: float = 2.5
@export var max_shake_offset: float = 0.6

var _target: Node3D
var _base_position: Vector3
var _trauma: float = 0.0


func _ready() -> void:
	_target = get_node_or_null(target_path) as Node3D
	if _target == null:
		push_warning("FollowCamera: no target set, camera will stay still.")
		return
	_base_position = _target.global_position + offset
	global_position = _base_position
	look_at(_target.global_position, Vector3.UP)


## Adds screen shake; 0.3 = small bump, 1.0 = huge hit.
func shake(amount: float) -> void:
	_trauma = minf(_trauma + amount, 1.0)


func _physics_process(delta: float) -> void:
	if _target == null:
		return
	var desired := _target.global_position + offset
	_base_position = _base_position.lerp(desired, 1.0 - exp(-follow_sharpness * delta))

	_trauma = maxf(_trauma - shake_decay * delta, 0.0)
	var strength := _trauma * _trauma * max_shake_offset
	var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * strength
	global_position = _base_position + jitter
