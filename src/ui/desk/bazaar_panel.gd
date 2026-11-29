class_name BazaarPanel
extends PanelContainer

signal purchase_completed(item_id: StringName)

var _service: InventoryService
var _campaign_id: String = ""
var _career_id: String = ""
var _purchase_buttons: Dictionary = {}

@onready var _purse_label: Label = %PurseLabel
@onready var _stock_list: VBoxContainer = %StockList
@onready var _status_label: Label = %StatusLabel


func configure(service: InventoryService, campaign_id: String, career_id: String) -> bool:
	if service == null or campaign_id.is_empty() or career_id.is_empty():
		return false
	_service = service
	_campaign_id = campaign_id
	_career_id = career_id
	refresh()
	return true


func get_purchase_button(item_id: StringName) -> Button:
	var value: Variant = _purchase_buttons.get(str(item_id))
	if value is Button:
		return value
	return null


func refresh(message: String = "") -> void:
	if _service == null or not is_inside_tree():
		return
	for child: Node in _stock_list.get_children():
		child.queue_free()
	_purchase_buttons.clear()
	var silver_count: int = _service.item_count(
		_campaign_id, _career_id, &"silver_shekel"
	)
	_purse_label.text = "Available purse: %d Silver Shekels" % silver_count
	_status_label.text = message
	for item: ItemDef in _service.get_bazaar_items():
		var price: int = _service.get_bazaar_price(item.id)
		var row := HBoxContainer.new()
		var description := Label.new()
		description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var category: String = (
			"Equipment · %s" % str(item.equip_slot).capitalize()
			if not item.equip_slot.is_empty()
			else "Supplies"
		)
		description.text = "%s  —  %s" % [item.display_name, category]
		description.tooltip_text = item.description
		row.add_child(description)
		var purchase_button := Button.new()
		purchase_button.name = "Buy_%s" % str(item.id)
		purchase_button.text = "Buy · %d" % price
		purchase_button.disabled = silver_count < price
		purchase_button.pressed.connect(_on_purchase_pressed.bind(item.id))
		row.add_child(purchase_button)
		_stock_list.add_child(row)
		_purchase_buttons[str(item.id)] = purchase_button


func _on_purchase_pressed(item_id: StringName) -> void:
	var purchased: bool = _service.purchase_item(_campaign_id, _career_id, item_id)
	var item: ItemDef = _service.get_item_definition(item_id)
	if purchased:
		var item_name: String = item.display_name if item != null else str(item_id)
		refresh("%s added to your satchel." % item_name)
		purchase_completed.emit(item_id)
	else:
		refresh("Purchase refused: insufficient silver or no satchel space.")
