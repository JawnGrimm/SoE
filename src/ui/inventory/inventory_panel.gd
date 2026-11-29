class_name InventoryPanel
extends PanelContainer

signal consumable_action_completed(accepted: bool, message: String)

var _service: InventoryService
var _campaign_id: String
var _career_id: String
var _resolver: ActionResolver
var _clock: SimClock
var _actor_id: String
var _era_id: StringName
var _institution_id: String

@onready var _content: VBoxContainer = %Content


func configure(service: InventoryService, campaign_id: String, career_id: String) -> bool:
	if service == null or campaign_id.is_empty() or career_id.is_empty():
		return false
	_service = service
	_campaign_id = campaign_id
	_career_id = career_id
	refresh()
	return true


func configure_action_resolver(
	resolver: ActionResolver,
	clock: SimClock,
	actor_id: String,
	era_id: StringName,
	institution_id: String
) -> void:
	_resolver = resolver
	_clock = clock
	_actor_id = actor_id
	_era_id = era_id
	_institution_id = institution_id


func refresh() -> void:
	if _service == null or not is_inside_tree():
		return
	for child: Node in _content.get_children():
		child.queue_free()
	var heading := Label.new()
	heading.text = "SATCHEL / TOOL DRAWER"
	heading.add_theme_font_size_override("font_size", 18)
	_content.add_child(heading)
	var inventory: Dictionary = _service.get_inventory(_campaign_id, _career_id)
	var equipped_value: Variant = inventory.get("equipped", [])
	var equipped: Array = equipped_value if equipped_value is Array else []
	var tool_heading := Label.new()
	tool_heading.text = "EQUIPPED GEAR"
	_content.add_child(tool_heading)
	for slot_index: int in InventoryService.EQUIPMENT_SLOTS.size():
		var slot_name: StringName = InventoryService.EQUIPMENT_SLOTS[slot_index]
		var stack_data: Dictionary = (
			equipped[slot_index]
			if slot_index < equipped.size() and equipped[slot_index] is Dictionary
			else {}
		)
		var row := HBoxContainer.new()
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text = "%s: %s" % [str(slot_name).capitalize(), _display_stack(stack_data)]
		if not stack_data.is_empty():
			var equipped_item: ItemDef = _service.get_item_definition(
				StringName(str(stack_data.get("id", "")))
			)
			if equipped_item != null:
				label.tooltip_text = equipped_item.description
		row.add_child(label)
		if not stack_data.is_empty():
			var unequip_button := Button.new()
			unequip_button.text = "Unequip"
			unequip_button.tooltip_text = "Move this tool back into the satchel."
			unequip_button.pressed.connect(_on_unequip_pressed.bind(slot_name))
			row.add_child(unequip_button)
		_content.add_child(row)
	var bag_heading := Label.new()
	bag_heading.text = "SATCHEL POCKETS"
	_content.add_child(bag_heading)
	var bag_value: Variant = inventory.get("bag", [])
	var bag: Array = bag_value if bag_value is Array else []
	for slot_index: int in bag.size():
		var stack_data: Dictionary = bag[slot_index] if bag[slot_index] is Dictionary else {}
		var row := HBoxContainer.new()
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text = "%02d  %s" % [slot_index + 1, _display_stack(stack_data)]
		row.add_child(label)
		if not stack_data.is_empty():
			var item_id: StringName = StringName(str(stack_data.get("id", "")))
			var item: ItemDef = _service.get_item_definition(item_id)
			if item != null:
				label.tooltip_text = item.description
			if item != null and not item.equip_slot.is_empty():
				var equip_button := Button.new()
				equip_button.text = "Equip"
				equip_button.tooltip_text = "Equip this %s in the tool drawer." % item.equip_slot
				equip_button.pressed.connect(_on_equip_pressed.bind(slot_index))
				row.add_child(equip_button)
			if (
				item != null
				and item.item_kind == &"consumable"
				and item.metadata.has("consumable_effect")
			):
				var consume_button := Button.new()
				var effect_value: Variant = item.metadata.get("consumable_effect", {})
				var effect: Dictionary = effect_value if effect_value is Dictionary else {}
				consume_button.text = str(effect.get("consume_button_label", "Consume"))
				consume_button.pressed.connect(_on_consume_pressed.bind(item_id))
				row.add_child(consume_button)
		_content.add_child(row)


func _display_stack(stack_data: Dictionary) -> String:
	if stack_data.is_empty():
		return "Empty"
	var item_id: StringName = StringName(str(stack_data.get("id", "")))
	var amount: int = ActionValue.to_int(stack_data.get("amount", 1))
	var definition: ItemDef = _service._catalog.items.get(item_id)
	var item_name: String = definition.display_name if definition != null else str(item_id)
	return "%s ×%d" % [item_name, amount]


func _on_consume_pressed(item_id: StringName) -> void:
	if _resolver == null or _clock == null:
		consumable_action_completed.emit(false, "The consumable action is not connected.")
		return
	var command: ActionCommand = ActionCommand.new()
	command.command_id = "satchel-consume-%s-%d" % [_campaign_id, _clock.tick]
	command.actor_id = _actor_id
	command.action_type = &"consume_item"
	command.issued_tick = _clock.tick
	command.payload = {
		"campaign_id": _campaign_id,
		"career_id": _career_id,
		"era_id": str(_era_id),
		"institution_id": _institution_id,
		"item_id": str(item_id),
		"amount": 1,
	}
	var result: ResolutionResult = _resolver.consume_item(command)
	if result.accepted:
		refresh()
		consumable_action_completed.emit(
			true, "Ration consumed. The Well Fed benefit lasts until the next period closes."
		)
	else:
		consumable_action_completed.emit(false, result.message)


func _on_equip_pressed(slot_index: int) -> void:
	if _service.equip(_campaign_id, _career_id, slot_index):
		refresh()


func _on_unequip_pressed(slot_type: StringName) -> void:
	if _service.unequip(_campaign_id, _career_id, slot_type):
		refresh()
