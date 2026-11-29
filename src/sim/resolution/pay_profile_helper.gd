class_name PayProfileHelper
extends RefCounted


static func apply(
	era: EraDef,
	assignment: AssignmentDef,
	action_type: StringName,
	inventory: InventoryService,
	campaign_id: String,
	career_id: String
) -> bool:
	if era == null or assignment == null or inventory == null:
		return false
	if action_type != &"stamp":
		return true
	var profile_id: String = str(assignment.metadata.get("pay_profile", ""))
	if profile_id.is_empty():
		return true
	var profiles_value: Variant = era.metadata.get("pay_profiles", {})
	if not profiles_value is Dictionary:
		return false
	var profiles: Dictionary = profiles_value
	var profile_value: Variant = profiles.get(profile_id, {})
	if not profile_value is Dictionary:
		return false
	var profile: Dictionary = profile_value
	var silver: int = ActionValue.to_int(profile.get("silver", 0))
	var rations: int = ActionValue.to_int(profile.get("rations", 0))
	silver += ActionValue.to_int(assignment.metadata.get("silver_delta", 0))
	rations += ActionValue.to_int(assignment.metadata.get("ration_delta", 0))
	if silver < 0 or rations < 0:
		return false
	var item_ids_value: Variant = era.metadata.get("pay_profile_items", {})
	if not item_ids_value is Dictionary:
		return false
	var item_ids: Dictionary = item_ids_value
	var silver_id: StringName = StringName(str(item_ids.get("silver", "")))
	var ration_id: StringName = StringName(str(item_ids.get("rations", "")))
	if (silver > 0 and silver_id.is_empty()) or (rations > 0 and ration_id.is_empty()):
		return false
	if silver > 0 and not inventory.add_item(campaign_id, career_id, silver_id, silver, true):
		return false
	if rations > 0 and not inventory.add_item(campaign_id, career_id, ration_id, rations, true):
		return false
	return true


static func preview_summary(
	era: EraDef,
	assignment: AssignmentDef,
	action_type: StringName,
	outcome: Dictionary,
	item_definitions: Dictionary
) -> String:
	var totals: Dictionary = {}
	var effects: Dictionary = ActionValue.effects_for_action(outcome, action_type == &"forge")
	_accumulate_effect_items(totals, effects.get("grant_item", null), 1)
	_accumulate_effect_items(totals, effects.get("consume_item", null), -1)
	if era != null and assignment != null and action_type == &"stamp":
		var profile_id: String = str(assignment.metadata.get("pay_profile", ""))
		var profiles: Dictionary = ActionValue.to_dictionary(era.metadata.get("pay_profiles", {}))
		var profile: Dictionary = ActionValue.to_dictionary(profiles.get(profile_id, {}))
		var silver: int = ActionValue.to_int(profile.get("silver", 0))
		var rations: int = ActionValue.to_int(profile.get("rations", 0))
		silver += ActionValue.to_int(assignment.metadata.get("silver_delta", 0))
		rations += ActionValue.to_int(assignment.metadata.get("ration_delta", 0))
		var item_ids: Dictionary = ActionValue.to_dictionary(
			era.metadata.get("pay_profile_items", {})
		)
		_accumulate_item_total(totals, str(item_ids.get("silver", "")), silver)
		_accumulate_item_total(totals, str(item_ids.get("rations", "")), rations)
	var labels: PackedStringArray = []
	for item_id_value: Variant in totals:
		var item_id: String = str(item_id_value)
		var amount: int = ActionValue.to_int(totals[item_id_value])
		if amount == 0:
			continue
		var item_name: String = item_id.replace("_", " ").capitalize()
		var item_value: Variant = item_definitions.get(
			StringName(item_id), item_definitions.get(item_id, null)
		)
		if item_value is ItemDef:
			var definition: ItemDef = item_value
			item_name = definition.display_name
		if item_id == "silver_shekel":
			item_name = "Silver"
		labels.append("%s%d %s" % ["+" if amount > 0 else "−", abs(amount), item_name])
	return " · ".join(labels)


static func _accumulate_effect_items(
	totals: Dictionary, effect_value: Variant, direction: int
) -> void:
	var entries: Array = effect_value if effect_value is Array else [effect_value]
	for entry_value: Variant in entries:
		if not entry_value is Dictionary:
			continue
		var entry: Dictionary = entry_value
		var item_id: String = str(entry.get("id", entry.get("item_id", "")))
		var amount: int = ActionValue.to_int(entry.get("amount", entry.get("quantity", 1)))
		_accumulate_item_total(totals, item_id, amount * direction)


static func _accumulate_item_total(totals: Dictionary, item_id: String, amount: int) -> void:
	if item_id.is_empty() or amount == 0:
		return
	totals[item_id] = ActionValue.to_int(totals.get(item_id, 0)) + amount


static func compensation_label(era: EraDef, assignment: AssignmentDef) -> String:
	if era == null or assignment == null:
		return "Pay: —"
	var profiles_value: Variant = era.metadata.get("pay_profiles", {})
	var profiles: Dictionary = profiles_value if profiles_value is Dictionary else {}
	var profile_value: Variant = profiles.get(str(assignment.metadata.get("pay_profile", "")), {})
	var profile: Dictionary = profile_value if profile_value is Dictionary else {}
	var authored_label: String = str(profile.get("display_label", ""))
	if not authored_label.is_empty():
		return authored_label
	var silver: int = ActionValue.to_int(profile.get("silver", 0))
	var rations: int = ActionValue.to_int(profile.get("rations", 0))
	silver += ActionValue.to_int(assignment.metadata.get("silver_delta", 0))
	rations += ActionValue.to_int(assignment.metadata.get("ration_delta", 0))
	if silver > 0 and rations > 0:
		return "Pay: Mixed"
	if silver > 0:
		return "Pay: Silver"
	if rations > 0:
		return "Pay: Rations"
	return "Pay: —"
