class_name DocketCard
extends Card

@onready var _face: PanelContainer = %Face
@onready var _title_label: Label = %Title
@onready var _size_badge: Label = %SizeBadge
@onready var _subtitle_label: Label = %Subtitle
@onready var _body_label: Label = %Body
@onready var _footer_label: Label = %Footer


func _card_ready() -> void:
	var layout: CardLayout = get_layout()
	if layout != null:
		layout.card_size = Vector2i(184, 145)
		layout.hide()
		set_card_size()
	self_modulate = Color.WHITE
	for label: Label in [_size_badge, _title_label, _subtitle_label, _body_label, _footer_label]:
		label.add_theme_color_override("font_color", Color("#1E1610"))
		label.add_theme_color_override("font_hover_color", Color("#1E1610"))
		label.add_theme_color_override("font_pressed_color", Color("#1E1610"))
		label.add_theme_color_override("font_focus_color", Color("#1E1610"))
		label.add_theme_color_override("font_disabled_color", Color("#2B2118"))
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_refresh_face()


func apply_data(data: DocketCardData) -> void:
	card_data = data
	_refresh_face()


func _refresh_face() -> void:
	if not is_node_ready():
		return
	var data_value: Variant = card_data
	if not data_value is DocketCardData:
		_title_label.text = "Unfiled record"
		_subtitle_label.text = ""
		_body_label.text = ""
		_footer_label.text = ""
		_size_badge.text = ""
		_size_badge.hide()
		return
	var data: DocketCardData = data_value
	_title_label.text = data.title
	_subtitle_label.text = data.subtitle
	_body_label.text = data.body
	_footer_label.text = data.footer
	_size_badge.visible = data.kind == &"assignment"
	match data.assignment_size:
		&"errand":
			_size_badge.text = "Errand"
		&"commission":
			_size_badge.text = "Commission"
		_:
			_size_badge.text = "Slip"
	var style: StyleBoxFlat = StyleBoxFlat.new()
	match data.kind:
		&"assignment":
			style.bg_color = Color("#D8B98E")
			style.border_color = Color("#5B3B25")
		&"challenge":
			style.bg_color = Color("#E2C98F")
			style.border_color = Color("#5E4520")
		&"epic":
			style.bg_color = Color("#C3C9B8")
			style.border_color = Color("#3D4B3F")
		_:
			style.bg_color = Color("#D0C5B0")
			style.border_color = Color("#4A4033")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_top = 10.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 10.0
	_face.add_theme_stylebox_override("panel", style)
