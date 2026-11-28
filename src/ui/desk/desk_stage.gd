class_name DeskStageController
extends Node2D

@onready var _overview_camera: PhantomCamera2D = %OverviewCamera
@onready var _assignment_camera: PhantomCamera2D = %AssignmentCamera
@onready var _challenge_camera: PhantomCamera2D = %ChallengeCamera
@onready var _epic_camera: PhantomCamera2D = %EpicCamera


func _ready() -> void:
	_set_focus(_overview_camera)


func focus_overview() -> void:
	_set_focus(_overview_camera)


func focus_assignment() -> void:
	_set_focus(_assignment_camera)


func focus_challenge() -> void:
	_set_focus(_challenge_camera)


func focus_epic() -> void:
	_set_focus(_epic_camera)


func _set_focus(active_camera: PhantomCamera2D) -> void:
	for camera: PhantomCamera2D in [
		_overview_camera, _assignment_camera, _challenge_camera, _epic_camera
	]:
		camera.priority = 1 if camera == active_camera else 0


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280, 360)), Color("#392b23"), true)
	draw_rect(Rect2(Vector2(28, 22), Vector2(1224, 316)), Color("#73543d"), true)
	draw_rect(Rect2(Vector2(38, 32), Vector2(1204, 296)), Color("#8b694b"), false, 4.0)
	draw_string(
		ThemeDB.fallback_font,
		Vector2(72, 104),
		"URUK  /  THE SCRIBE'S WORKTABLE",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		20,
		Color("#f0dfbd")
	)
	_draw_tablet(Vector2(190, 116), "WORK", Color("#c9a477"))
	_draw_tablet(Vector2(530, 116), "DISPUTE", Color("#d3b57f"))
	_draw_tablet(Vector2(870, 116), "RECKONING", Color("#b9b69c"))
	draw_line(Vector2(420, 130), Vector2(480, 282), Color("#c9a477"), 8.0, true)
	draw_line(Vector2(420, 130), Vector2(480, 282), Color("#4d3929"), 2.0, true)
	draw_circle(Vector2(1130, 244), 34.0, Color("#9b7650"))
	draw_circle(Vector2(1130, 244), 24.0, Color("#60442f"))
	draw_circle(Vector2(1130, 244), 8.0, Color("#d6bd91"))


func _draw_tablet(origin: Vector2, label: String, tablet_color: Color) -> void:
	var points: PackedVector2Array = PackedVector2Array(
		[
			origin + Vector2(0, 12),
			origin + Vector2(34, 0),
			origin + Vector2(226, 0),
			origin + Vector2(246, 18),
			origin + Vector2(238, 148),
			origin + Vector2(14, 148),
		]
	)
	draw_colored_polygon(points, tablet_color)
	draw_polyline(points, Color("#57402e"), 3.0, true)
	draw_string(
		ThemeDB.fallback_font,
		origin + Vector2(18, 36),
		label,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		15,
		Color("#4b3828")
	)
	for row_index: int in range(4):
		var y: float = origin.y + 58.0 + float(row_index) * 18.0
		draw_line(
			Vector2(origin.x + 20, y),
			Vector2(origin.x + 150 + float((row_index % 2) * 34), y),
			Color("#6b4e35"),
			3.0,
			true
		)
