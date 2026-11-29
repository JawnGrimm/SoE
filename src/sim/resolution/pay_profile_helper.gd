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
