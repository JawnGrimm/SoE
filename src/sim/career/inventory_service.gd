class_name InventoryService
extends RefCounted

const BAG_SIZE: int = 12
const EQUIPMENT_SLOTS: Array[StringName] = [&"seal", &"stylus", &"clothing", &"footwear"]

var _database: CampaignDB
var _catalog: ContentCatalog
var _item_database: IKItemDatabase


func configure(database: CampaignDB, catalog: ContentCatalog) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	_database = database
	_catalog = catalog
	_item_database = IKItemDatabase.new()
	for definition: ItemDef in catalog.items.values():
		var kit_item := IKItemDefinition.new()
		kit_item.id = definition.id
		kit_item.display_name = definition.display_name
		kit_item.description = definition.description
		kit_item.max_stack = definition.max_stack
		kit_item.category = definition.item_kind
		kit_item.equip_slot = definition.equip_slot
		kit_item.properties = definition.metadata.duplicate(true)
		_item_database.add_item(kit_item)
	return _item_database.validate().is_empty()


func get_item_definition(item_id: StringName) -> ItemDef:
	return _catalog.items.get(item_id) if _catalog != null else null


func get_bazaar_items() -> Array[ItemDef]:
	var stock: Array[ItemDef] = []
	if _catalog == null:
		return stock
	for definition: ItemDef in _catalog.items.values():
		if get_bazaar_price(definition.id) > 0:
			stock.append(definition)
	stock.sort_custom(_sort_bazaar_items)
	return stock


func get_bazaar_price(item_id: StringName) -> int:
	var definition: ItemDef = get_item_definition(item_id)
	if definition == null:
		return 0
	return maxi(0, ActionValue.to_int(definition.metadata.get("bazaar_price", 0)))


func purchase_item(
	campaign_id: String, career_id: String, item_id: StringName, amount: int = 1
) -> bool:
	var definition: ItemDef = get_item_definition(item_id)
	var unit_price: int = get_bazaar_price(item_id)
	if (
		definition == null
		or unit_price < 1
		or amount < 1
		or amount > 999
		or not _database.begin_transaction()
	):
		return false
	var total_price: int = unit_price * amount
	var success: bool = consume_item(campaign_id, career_id, &"silver_shekel", total_price, true)
	if success:
		success = add_item(campaign_id, career_id, item_id, amount, true)
	if not success:
		_database.rollback_transaction()
		return false
	if not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	return true


func _sort_bazaar_items(left: ItemDef, right: ItemDef) -> bool:
	return left.display_name < right.display_name


func _activate_period_buff(
	campaign_id: String,
	career_id: String,
	buff_id: String,
	duration_periods: int,
	modifiers: Dictionary,
	display_name: String = ""
) -> bool:
	if buff_id.is_empty() or duration_periods < 1:
		return false
	var state: Dictionary = _career_state(campaign_id, career_id)
	if state.is_empty():
		return false
	var buffs_value: Variant = state.get("period_buffs", {})
	var buffs: Dictionary = buffs_value if buffs_value is Dictionary else {}
	buffs[buff_id] = {
		"remaining_periods": duration_periods,
		"started_period": _database._get_campaign_period(campaign_id),
		"display_name": display_name if not display_name.is_empty() else buff_id.capitalize(),
		"modifiers": modifiers.duplicate(true),
	}
	state["period_buffs"] = buffs
	return _save_period_buff_state(campaign_id, career_id, state)


func _get_active_period_buffs(campaign_id: String, career_id: String) -> Dictionary:
	var state: Dictionary = _career_state(campaign_id, career_id)
	var buffs_value: Variant = state.get("period_buffs", {})
	var buffs: Dictionary = buffs_value if buffs_value is Dictionary else {}
	return buffs.duplicate(true)


func _get_period_buff_modifiers(campaign_id: String, career_id: String) -> Dictionary:
	var modifiers: Dictionary = {}
	var buffs: Dictionary = _get_active_period_buffs(campaign_id, career_id)
	for buff_value: Variant in buffs.values():
		if not buff_value is Dictionary:
			continue
		var buff: Dictionary = {}
		if buff_value is Dictionary:
			buff = buff_value
		var modifier_value: Variant = buff.get("modifiers", {})
		if not modifier_value is Dictionary:
			continue
		var buff_modifiers: Dictionary = modifier_value
		for key: Variant in buff_modifiers:
			var value: Variant = buff_modifiers[key]
			if value is int or value is float:
				modifiers[key] = (
					ActionValue.to_float(modifiers.get(key, 0.0)) + ActionValue.to_float(value)
				)

	return modifiers


func _clear_period_buffs(campaign_id: String, career_id: String) -> bool:
	var state: Dictionary = _career_state(campaign_id, career_id)
	if state.is_empty():
		return false
	var buffs_value: Variant = state.get("period_buffs", {})
	var buffs: Dictionary = {}
	if buffs_value is Dictionary:
		buffs = buffs_value
	if buffs.is_empty():
		return true
	state["period_buffs"] = {}
	return _save_period_buff_state(campaign_id, career_id, state)


func _save_period_buff_state(campaign_id: String, career_id: String, state: Dictionary) -> bool:
	return _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(state), campaign_id, career_id]
	)


func get_inventory(campaign_id: String, career_id: String) -> Dictionary:
	var state: Dictionary = _career_state(campaign_id, career_id)
	var inventory_value: Variant = state.get("inventory", {})
	var inventory: Dictionary = inventory_value if inventory_value is Dictionary else {}
	return inventory.duplicate(true)


func initialize_starter(
	campaign_id: String,
	career_id: String,
	career_def: CareerDef,
	in_transaction: bool = false,
	starting_items_value: Variant = null
) -> bool:
	if career_def == null:
		return false
	var starter_value: Variant = (
		starting_items_value
		if starting_items_value is Array
		else career_def.metadata.get("starting_items", _default_starter_items())
	)
	var inventory: Dictionary = _build_starter_inventory(starter_value)
	if inventory.is_empty():
		return false
	return _save_inventory(campaign_id, career_id, inventory, in_transaction)


func _default_starter_items() -> Array[Dictionary]:
	return [
		{"id": "reed_stylus_sharpened", "amount": 1, "equip": true},
		{"id": "official_storehouse_seal", "amount": 1, "equip": true},
		{"id": "silver_shekel", "amount": 3},
	]


# gdlint: disable=max-returns
func _build_starter_inventory(starter_value: Variant) -> Dictionary:
	if not starter_value is Array:
		return {}
	var inventory: Dictionary = _empty_inventory()
	var bag: IKContainer = _container_from(inventory.get("bag", []), &"satchel")
	for entry_value: Variant in starter_value:
		if not entry_value is Dictionary:
			return {}
		var entry: Dictionary = entry_value
		var item_id: StringName = StringName(str(entry.get("id", "")))
		var amount: int = ActionValue.to_int(entry.get("amount", 1))
		if not _catalog.items.has(item_id) or amount < 1:
			return {}
		if not bag.add(item_id, amount, false).ok:
			return {}
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	for entry_value: Variant in starter_value:
		if not entry_value is Dictionary:
			continue
		var entry: Dictionary = entry_value
		if not ActionValue.to_bool(entry.get("equip", false)):
			continue
		var item_id: StringName = StringName(str(entry.get("id", "")))
		var item: ItemDef = _catalog.items.get(item_id)
		if item == null or item.equip_slot.is_empty():
			return {}
		var target_slot: int = EQUIPMENT_SLOTS.find(item.equip_slot)
		if target_slot < 0:
			return {}
		var existing_stack: IKItemStack = equipped.get_stack(target_slot)
		if existing_stack != null:
			if not ActionValue.to_bool(entry.get("replace", false)):
				continue
			var destination: Dictionary = bag.find_place(existing_stack)
			if destination.is_empty():
				return {}
			var return_transaction: IKTransaction = IKTransaction.new()
			return_transaction.move(
				equipped, target_slot, bag, ActionValue.to_int(destination.get("slot", -1))
			)
			if not return_transaction.commit().ok:
				return {}
		var bag_slots: PackedInt32Array = bag.find_slots(item_id)
		if bag_slots.is_empty() or not equipped.is_slot_empty(target_slot):
			return {}
		var equip_transaction: IKTransaction = IKTransaction.new()
		equip_transaction.move(bag, bag_slots[0], equipped, target_slot)
		if not equip_transaction.commit().ok:
			return {}
	inventory["bag"] = _serialize_container(bag)
	inventory["equipped"] = _serialize_container(equipped)
	return inventory


func inherit_clean_starter(
	campaign_id: String,
	career_id: String,
	career_def: CareerDef,
	in_transaction: bool = false,
	starting_items_value: Variant = null
) -> bool:
	return initialize_starter(
		campaign_id, career_id, career_def, in_transaction, starting_items_value
	)


# gdlint: disable=max-returns
func transfer_heirlooms(
	campaign_id: String,
	predecessor_career_id: String,
	descendant_career_id: String,
	in_transaction: bool = false
) -> bool:
	if (
		campaign_id.is_empty()
		or predecessor_career_id.is_empty()
		or descendant_career_id.is_empty()
		or predecessor_career_id == descendant_career_id
	):
		return false
	var owns_transaction: bool = not in_transaction
	if owns_transaction and not _database.begin_transaction():
		return false
	var source: Dictionary = get_inventory(campaign_id, predecessor_career_id)
	var destination: Dictionary = get_inventory(campaign_id, descendant_career_id)
	if source.is_empty():
		if owns_transaction and not _database.commit_transaction():
			_database.rollback_transaction()
			return false
		return true
	if destination.is_empty():
		if owns_transaction:
			_database.rollback_transaction()
		return false
	var source_bag: Array = source.get("bag", []) if source.get("bag", []) is Array else []
	var source_equipped: Array = (
		source.get("equipped", []) if source.get("equipped", []) is Array else []
	)
	var destination_bag: Array = (
		destination.get("bag", []) if destination.get("bag", []) is Array else []
	)
	var destination_equipped: Array = (
		destination.get("equipped", []) if destination.get("equipped", []) is Array else []
	)
	var moved_any: bool = false
	for source_slot: int in source_bag.size():
		var stack_value: Variant = source_bag[source_slot]
		if not stack_value is Dictionary:
			continue
		var stack: Dictionary = stack_value
		var item_id: StringName = StringName(str(stack.get("id", "")))
		if not _item_is_heirloom(item_id):
			continue
		_remove_serialized_item(destination_bag, destination_equipped, item_id)
		var target_slot: int = _find_empty_serialized_slot(destination_bag)
		if target_slot < 0:
			if owns_transaction:
				_database.rollback_transaction()
			return false
		destination_bag[target_slot] = stack.duplicate(true)
		source_bag[source_slot] = {}
		moved_any = true
	for source_slot: int in source_equipped.size():
		var stack_value: Variant = source_equipped[source_slot]
		if not stack_value is Dictionary:
			continue
		var stack: Dictionary = stack_value
		var item_id: StringName = StringName(str(stack.get("id", "")))
		if not _item_is_heirloom(item_id):
			continue
		_remove_serialized_item(destination_bag, destination_equipped, item_id)
		var definition: ItemDef = get_item_definition(item_id)
		var equip_slot: int = (
			EQUIPMENT_SLOTS.find(definition.equip_slot) if definition != null else -1
		)
		var equipped_target_value: Variant = (
			destination_equipped[equip_slot]
			if equip_slot >= 0 and equip_slot < destination_equipped.size()
			else null
		)
		var equipped_target: Dictionary = (
			equipped_target_value if equipped_target_value is Dictionary else {}
		)
		if (
			equip_slot >= 0
			and equip_slot < destination_equipped.size()
			and equipped_target.is_empty()
		):
			destination_equipped[equip_slot] = stack.duplicate(true)
		else:
			var target_slot: int = _find_empty_serialized_slot(destination_bag)
			if target_slot < 0:
				if owns_transaction:
					_database.rollback_transaction()
				return false
			destination_bag[target_slot] = stack.duplicate(true)
		source_equipped[source_slot] = {}
		moved_any = true
	if moved_any:
		source["bag"] = source_bag
		source["equipped"] = source_equipped
		destination["bag"] = destination_bag
		destination["equipped"] = destination_equipped
		if not (
			_save_inventory(campaign_id, predecessor_career_id, source, true)
			and _save_inventory(campaign_id, descendant_career_id, destination, true)
		):
			if owns_transaction:
				_database.rollback_transaction()
			return false
	if owns_transaction and not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	return true


# gdlint: enable=max-returns
func _item_is_heirloom(item_id: StringName) -> bool:
	var definition: ItemDef = get_item_definition(item_id)
	return definition != null and ActionValue.to_bool(definition.metadata.get("heirloom", false))


func _remove_serialized_item(bag: Array, equipped: Array, item_id: StringName) -> void:
	for container: Array in [bag, equipped]:
		for slot: int in container.size():
			var stack_value: Variant = container[slot]
			var stack: Dictionary = stack_value if stack_value is Dictionary else {}
			if not stack.is_empty() and str(stack.get("id", "")) == str(item_id):
				container[slot] = {}


func _find_empty_serialized_slot(container: Array) -> int:
	for slot: int in container.size():
		var value: Variant = container[slot]
		var stack: Dictionary = value if value is Dictionary else {}
		if stack.is_empty():
			return slot
	return -1


func add_item(
	campaign_id: String,
	career_id: String,
	item_id: StringName,
	amount: int,
	in_transaction: bool = false
) -> bool:
	if amount <= 0 or not _catalog.items.has(item_id):
		return false
	return _mutate_bag(campaign_id, career_id, item_id, amount, false, in_transaction)


func consume_item(
	campaign_id: String,
	career_id: String,
	item_id: StringName,
	amount: int,
	in_transaction: bool = false
) -> bool:
	if amount <= 0:
		return false
	return _mutate_bag(campaign_id, career_id, item_id, amount, true, in_transaction)


func item_count(campaign_id: String, career_id: String, item_id: StringName) -> int:
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var bag: IKContainer = _container_from(inventory.get("bag", []), &"satchel")
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	return bag.count(item_id) + equipped.count(item_id)


func has_item(campaign_id: String, career_id: String, item_id: StringName) -> bool:
	return item_count(campaign_id, career_id, item_id) > 0


func is_equipped(campaign_id: String, career_id: String, item_id: StringName) -> bool:
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	return equipped.count(item_id) > 0


func equip(campaign_id: String, career_id: String, bag_slot: int) -> bool:
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var bag: IKContainer = _container_from(inventory.get("bag", []), &"satchel")
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	var definition: IKItemDefinition = bag.get_definition(bag_slot)
	if definition == null or not EQUIPMENT_SLOTS.has(definition.equip_slot):
		return false
	var target_slot: int = EQUIPMENT_SLOTS.find(definition.equip_slot)
	if not equipped.is_slot_empty(target_slot):
		return false
	var result: IKResult = IKTransaction.new().move(bag, bag_slot, equipped, target_slot).commit()
	if not result.ok:
		return false
	inventory["bag"] = _serialize_container(bag)
	inventory["equipped"] = _serialize_container(equipped)
	return _save_inventory(campaign_id, career_id, inventory)


func unequip(campaign_id: String, career_id: String, slot_type: StringName) -> bool:
	var target_slot: int = EQUIPMENT_SLOTS.find(slot_type)
	if target_slot < 0:
		return false
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var bag: IKContainer = _container_from(inventory.get("bag", []), &"satchel")
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	if equipped.is_slot_empty(target_slot):
		return false
	var destination: Dictionary = bag.find_place(equipped.get_stack(target_slot))
	if destination.is_empty():
		return false
	var transaction: IKTransaction = IKTransaction.new()
	transaction.move(equipped, target_slot, bag, ActionValue.to_int(destination.get("slot", -1)))
	var result: IKResult = transaction.commit()
	if not result.ok:
		return false
	inventory["bag"] = _serialize_container(bag)
	inventory["equipped"] = _serialize_container(equipped)
	return _save_inventory(campaign_id, career_id, inventory)


func get_passive_modifiers(campaign_id: String, career_id: String) -> Dictionary:
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var equipped: IKContainer = _container_from(inventory.get("equipped", []), &"tool_drawer")
	var modifiers: Dictionary = {}
	for slot: int in equipped.size():
		var stack: IKItemStack = equipped.get_stack(slot)
		if stack == null:
			continue
		var item: ItemDef = _catalog.items.get(stack.item_id)
		if item == null:
			continue
		for key: Variant in item.passive_modifiers:
			var value: Variant = item.passive_modifiers[key]
			if value is int or value is float:
				modifiers[key] = (
					ActionValue.to_float(modifiers.get(key, 0.0)) + ActionValue.to_float(value)
				)
	for item_id: StringName in _catalog.items:
		var carried_item: ItemDef = _catalog.items[item_id]
		if carried_item.item_kind != &"contraband":
			continue
		var carried_amount: int = item_count(campaign_id, career_id, item_id)
		if carried_amount <= 0:
			continue
		for modifier_key: Variant in carried_item.passive_modifiers:
			var modifier_value: Variant = carried_item.passive_modifiers[modifier_key]
			if modifier_value is int or modifier_value is float:
				modifiers[modifier_key] = (
					ActionValue.to_float(modifiers.get(modifier_key, 0.0))
					+ ActionValue.to_float(modifier_value) * carried_amount
				)
	return modifiers


func get_route_unlocks(campaign_id: String, career_id: String) -> Array[Dictionary]:
	var unlocks: Array[Dictionary] = []
	for item_id: StringName in _catalog.items:
		if not has_item(campaign_id, career_id, item_id):
			continue
		var item: ItemDef = _catalog.items[item_id]
		if not item.metadata.has("unlocks_route"):
			continue
		var from_id: String = str(item.metadata.get("route_from", ""))
		var to_id: String = str(item.metadata.get("route_to", ""))
		if from_id.is_empty() or to_id.is_empty():
			continue
		var route_unlock: Dictionary = {
			"route_id": str(item.metadata.get("unlocks_route", "")),
			"from_id": from_id,
			"to_id": to_id,
			"bidirectional": ActionValue.to_bool(item.metadata.get("bidirectional", false)),
		}
		unlocks.append(route_unlock)
	return unlocks


func get_context_flags(campaign_id: String, career_id: String) -> Dictionary:
	var result: Dictionary = {}
	var contraband_heat: int = 0
	var equipped_slots: Dictionary = {"footwear": "", "clothing": "", "seal": ""}
	for item_id: StringName in _catalog.items:
		var key: String = str(item_id)
		var amount: int = item_count(campaign_id, career_id, item_id)
		result["has_item_%s" % key] = amount > 0
		result["item_count_%s" % key] = amount
		result["item_equipped_%s" % key] = is_equipped(campaign_id, career_id, item_id)
		var item: ItemDef = _catalog.items[item_id]
		if is_equipped(campaign_id, career_id, item_id):
			var slot_name: String = str(item.equip_slot)
			if equipped_slots.has(slot_name) and str(equipped_slots[slot_name]).is_empty():
				equipped_slots[slot_name] = key
		if item.item_kind == &"contraband":
			contraband_heat += ActionValue.to_int(item.metadata.get("heat", 0)) * amount
	result["contraband_heat"] = contraband_heat
	for slot_name: String in ["footwear", "clothing", "seal"]:
		var equipped_id: String = str(equipped_slots.get(slot_name, ""))
		result["has_equipped_%s" % slot_name] = not equipped_id.is_empty()
		result["item_equipped_slot_%s" % slot_name] = not equipped_id.is_empty()
		result["equipped_%s_id" % slot_name] = equipped_id
	return result


func _mutate_bag(
	campaign_id: String,
	career_id: String,
	item_id: StringName,
	amount: int,
	consume: bool,
	in_transaction: bool
) -> bool:
	var inventory: Dictionary = get_inventory(campaign_id, career_id)
	var bag: IKContainer = _container_from(inventory.get("bag", []), &"satchel")
	var result: IKResult = (
		bag.remove(item_id, amount) if consume else bag.add(item_id, amount, false)
	)
	if not result.ok:
		return false
	inventory["bag"] = _serialize_container(bag)
	return _save_inventory(campaign_id, career_id, inventory, in_transaction)


func _save_inventory(
	campaign_id: String, career_id: String, inventory: Dictionary, in_transaction: bool = false
) -> bool:
	if not in_transaction and not _database.begin_transaction():
		return false
	var state: Dictionary = _career_state(campaign_id, career_id)
	if state.is_empty():
		if not in_transaction:
			_database.rollback_transaction()
		return false
	state["inventory"] = inventory.duplicate(true)
	var ok: bool = _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(state), campaign_id, career_id]
	)
	if not ok:
		if not in_transaction:
			_database.rollback_transaction()
		return false
	if in_transaction:
		return true
	if not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	return true


func _career_state(campaign_id: String, career_id: String) -> Dictionary:
	var rows: Array[Dictionary] = _database.query(
		"SELECT career_state_json FROM careers WHERE campaign_id = ? AND id = ?;",
		[campaign_id, career_id]
	)
	if rows.is_empty():
		return {}
	var value: Variant = JSON.parse_string(str(rows[0].get("career_state_json", "{}")))
	return value if value is Dictionary else {}


func _empty_inventory() -> Dictionary:
	return {"bag": [], "equipped": [{}, {}, {}, {}]}


func _container_from(saved_value: Variant, container_id: StringName) -> IKContainer:
	var container := IKContainer.new(container_id, BAG_SIZE, _item_database)
	if container_id == &"tool_drawer":
		container = IKContainer.new(container_id, EQUIPMENT_SLOTS.size(), _item_database)
		for slot_index: int in EQUIPMENT_SLOTS.size():
			container.set_slot_rule(slot_index, IKEquipSlotRule.new(EQUIPMENT_SLOTS[slot_index]))
	if not saved_value is Array:
		return container
	var saved: Array = saved_value
	var restored_slots: Array = []
	restored_slots.resize(container.size())
	restored_slots.fill(null)
	var restore_transaction := IKTransaction.new()
	for index: int in mini(saved.size(), container.size()):
		if not saved[index] is Dictionary:
			continue
		var stack_data: Dictionary = saved[index]
		var item_id: StringName = StringName(str(stack_data.get("id", "")))
		var amount: int = ActionValue.to_int(stack_data.get("amount", 0))
		if item_id == &"" or amount <= 0 or not _item_database.has_item(item_id):
			continue
		var item_definition: IKItemDefinition = _item_database.get_item(item_id)
		if amount > item_definition.get_effective_max_stack():
			continue
		var stack := IKItemStack.new(
			item_id, amount, "", ActionValue.to_dictionary(stack_data.get("data", {}))
		)
		if not container.can_accept(index, stack):
			continue
		restored_slots[index] = stack
		restore_transaction.add(container, item_id, amount, false, stack.data)
	var restore_result: IKResult = restore_transaction.rearrange(container, restored_slots).commit()
	if not restore_result.ok:
		push_warning(
			(
				"Inventory %s could not restore saved slots: %s"
				% [container_id, restore_result.message]
			)
		)
	return container


func _serialize_container(container: IKContainer) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot: int in container.size():
		var stack: IKItemStack = container.get_stack(slot)
		if stack == null:
			result.append({})
		else:
			result.append({"id": str(stack.item_id), "amount": stack.amount, "data": stack.data})
	return result
