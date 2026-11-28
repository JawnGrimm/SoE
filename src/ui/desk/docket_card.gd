class_name DocketCard
extends Card

@onready var _face: PanelContainer = %Face
@onready var _title_label: Label = %Title
@onready var _subtitle_label: Label = %Subtitle
@onready var _body_label: Label = %Body
@onready var _footer_label: Label = %Footer


func _card_ready() -> void:
	var layout: CardLayout = get_layout()
	if layout != null:
		layout.card_size = Vector2i(224, 152)
		layout.hide()
		set_card_size()
	self_modulate = Color.WHITE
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
		return
	var data: DocketCardData = data_value
	_title_label.text = data.title
	_subtitle_label.text = data.subtitle
	_body_label.text = data.body
	_footer_label.text = data.footer
	var style: StyleBoxFlat = StyleBoxFlat.new()
	match data.kind:
		&"assignment":
			style.bg_color = Color("#d6b58a")
			style.border_color = Color("#6f4b2e")
		&"challenge":
			style.bg_color = Color("#d9c28b")
			style.border_color = Color("#725526")
		&"epic":
			style.bg_color = Color("#b6c0b1")
			style.border_color = Color("#46574b")
		_:
			style.bg_color = Color("#c8c0ae")
			style.border_color = Color("#555044")
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_top = 10.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 10.0
	_face.add_theme_stylebox_override("panel", style)
