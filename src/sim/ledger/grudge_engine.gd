class_name GrudgeEngine
extends RefCounted

var _database: CampaignDB
var _ledger: GrudgeLedgerRepository
var _catalog: ContentCatalog


func configure(database: CampaignDB, catalog: ContentCatalog) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	_database = database
	_ledger = database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	_catalog = catalog
	return _ledger != null


# gdlint: disable=max-returns
func prepare_encounter(
	campaign_id: String, era_id: StringName, challenge: ChallengeDef, current_period: int
) -> Dictionary:
	var result: Dictionary = {
		"eligible": false,
		"recent_grudge_weight": 0,
		"cumulative_audit_heat": 0,
		"outstanding_grudge_count": 0,
		"encounter": {},
	}
	if not _ready() or campaign_id.is_empty() or challenge == null or current_period < 0:
		return result
	var config_value: Variant = challenge.metadata.get("grudge_ledger", {})
	if not config_value is Dictionary:
		return result
	var config: Dictionary = config_value
	var history_periods: int = maxi(1, ActionValue.to_int(config.get("history_periods", 0)))
	var max_grudges: int = maxi(1, ActionValue.to_int(config.get("max_unresolved_grudges", 0)))
	var event_weights_value: Variant = config.get("event_weights", {})
	if history_periods < 1 or max_grudges < 1 or not event_weights_value is Dictionary:
		return result
	var event_weights: Dictionary = event_weights_value
	var minimum_period: int = maxi(0, ActionValue.to_int(config.get("minimum_period", 0)))
	var minimum_record_count: int = maxi(
		0, ActionValue.to_int(config.get("minimum_record_count", 0))
	)
	if current_period < minimum_period:
		return result
	var record_count_rows: Array[Dictionary] = _database.query(
		"SELECT COUNT(*) AS count FROM work_records WHERE campaign_id = ?;", [campaign_id]
	)
	var record_count: int = (
		ActionValue.to_int(record_count_rows[0].get("count", 0))
		if not record_count_rows.is_empty()
		else 0
	)
	if record_count < minimum_record_count:
		return result
	var recent_history: Array[Dictionary] = _ledger.get_recent_history(
		campaign_id, current_period, history_periods
	)
	var registration_failed: bool = false
	for record: Dictionary in recent_history:
		var record_payload: Dictionary = _parse_dictionary(record.get("payload_json", "{}"))
		var tags_value: Variant = record_payload.get("record_tags", [])
		if not tags_value is Array:
			continue
		var event_kind: String = ""
		var event_weight: int = 0
		for tag_value: Variant in tags_value:
			var candidate_kind: String = str(tag_value)
			if not event_weights.has(candidate_kind):
				continue
			var candidate_weight: int = ActionValue.to_int(event_weights[candidate_kind])
			if candidate_weight > event_weight:
				event_kind = candidate_kind
				event_weight = candidate_weight
		if event_kind.is_empty() or event_weight <= 0:
			continue
		var created_period: int = ActionValue.to_int(record.get("created_period", -1))
		var work_record_id: String = str(record.get("work_record_id", ""))
		if created_period < 0 or work_record_id.is_empty():
			continue
		var petitioner_id: String = str(
			record.get("petitioner_id", record_payload.get("petitioner_id", ""))
		)
		var institution_id: String = str(record.get("institution_id", ""))
		var grudge_id: String = _stable_id(campaign_id, work_record_id)
		if not (
			_ledger
			. register_grudge(
				{
					"id": grudge_id,
					"campaign_id": campaign_id,
					"work_record_id": work_record_id,
					"petitioner_id": petitioner_id,
					"beneficiary_actor_id": str(record_payload.get("beneficiary_actor_id", "")),
					"victim_actor_id": str(record_payload.get("victim_actor_id", "")),
					"institution_id": institution_id,
					"event_kind": event_kind,
					"grudge_weight": event_weight,
					"created_period": created_period,
				}
			)
		):
			registration_failed = true
			break
	if registration_failed:
		return result
	while true:
		var unresolved: Array[Dictionary] = _ledger.get_unresolved_grudges(
			campaign_id, max_grudges, maxi(0, current_period - history_periods + 1)
		)
		var recent_weight: int = 0
		var groups: Dictionary = {}
		for grudge: Dictionary in unresolved:
			# A grievance is eligible for one originating challenge. If its challenge
			# is resolved without restitution, it remains historical pressure but is
			# not recycled as a fresh encounter on every later docket.
			if not str(grudge.get("challenged_by_challenge_id", "")).is_empty():
				continue
			var created_period: int = ActionValue.to_int(grudge.get("created_period", -1))
			if created_period < 0 or current_period - created_period >= history_periods:
				continue
			recent_weight += ActionValue.to_int(grudge.get("grudge_weight", 0))
			var petitioner_id: String = str(grudge.get("petitioner_id", ""))
			var institution_id: String = str(grudge.get("institution_id", ""))
			var group_key: String = (
				"petitioner:%s" % petitioner_id
				if not petitioner_id.is_empty()
				else "institution:%s" % institution_id
			)
			if not groups.has(group_key):
				groups[group_key] = {"weight": 0, "events": []}
			var group: Dictionary = groups[group_key]
			group["weight"] = (
				ActionValue.to_int(group.get("weight", 0))
				+ ActionValue.to_int(grudge.get("grudge_weight", 0))
			)
			var events_value: Variant = group.get("events", [])
			var events: Array = events_value if events_value is Array else []
			events.append(grudge)
			group["events"] = events
			groups[group_key] = group
		var cumulative_heat: int = _ledger.get_cumulative_audit_heat(campaign_id)
		result["recent_grudge_weight"] = recent_weight
		result["cumulative_audit_heat"] = cumulative_heat
		result["outstanding_grudge_count"] = _ledger.get_unresolved_grudge_count(campaign_id)
		if groups.is_empty():
			break
		var minimum_weight: int = maxi(1, ActionValue.to_int(config.get("minimum_group_weight", 0)))
		var group_keys: Array = groups.keys()
		group_keys.sort()
		var selected_group: Dictionary = {}
		var selected_group_key: String = ""
		for group_key_value: Variant in group_keys:
			var group_key: String = str(group_key_value)
			var group: Dictionary = groups[group_key]
			if ActionValue.to_int(group.get("weight", 0)) < minimum_weight:
				continue
			if (
				selected_group.is_empty()
				or (
					ActionValue.to_int(group.get("weight", 0))
					> ActionValue.to_int(selected_group.get("weight", 0))
				)
			):
				selected_group = group
				selected_group_key = group_key
		if selected_group.is_empty():
			break
		var selected_events_value: Variant = selected_group.get("events", [])
		var selected_events: Array = selected_events_value if selected_events_value is Array else []
		if selected_events.is_empty():
			break
		selected_events.sort_custom(_grudge_priority_before)
		var selected_value: Variant = selected_events[0]
		if not selected_value is Dictionary:
			break
		var selected_grudge: Dictionary = selected_value
		var auditor_definition_id: StringName = StringName(str(config.get("auditor_actor_id", "")))
		var auditor_definition: ActorDef = _catalog.actors.get(auditor_definition_id)
		if auditor_definition == null or not auditor_definition.era_ids.has(era_id):
			break
		var auditor_actor_id: String = _campaign_actor_id(campaign_id, auditor_definition.id)
		var auditor_record: Dictionary = _ledger.get_actor(campaign_id, auditor_actor_id)
		if auditor_record.is_empty():
			break
		var petitioner_def_id: String = str(selected_grudge.get("petitioner_id", ""))
		var petitioner_actor_id: String = (
			_campaign_actor_id(campaign_id, StringName(petitioner_def_id))
			if not petitioner_def_id.is_empty()
			else ""
		)
		var petitioner_record: Dictionary = (
			_ledger.get_actor(campaign_id, petitioner_actor_id)
			if not petitioner_actor_id.is_empty()
			else {}
		)
		var record_payload: Dictionary = _parse_dictionary(
			selected_grudge.get("payload_json", "{}")
		)
		var petitioner_name: String = str(
			petitioner_record.get(
				"display_name",
				record_payload.get(
					"petitioner_name", config.get("institutional_claimant_label", "")
				)
			)
		)
		if petitioner_name.strip_edges().is_empty():
			break
		var relationship: String = _resolve_relationship(
			campaign_id, auditor_record, petitioner_record, config
		)
		if relationship.is_empty():
			break
		var assignment_id: StringName = StringName(str(record_payload.get("assignment_id", "")))
		var assignment: AssignmentDef = _catalog.assignments.get(assignment_id)
		var assignment_name: String = (
			assignment.display_name
			if assignment != null
			else str(selected_grudge.get("subject", ""))
		)
		if assignment_name.strip_edges().is_empty():
			break
		var created_period: int = ActionValue.to_int(
			selected_grudge.get("created_period", current_period)
		)
		var periods_ago: int = maxi(0, current_period - created_period)
		var event_kind: String = str(selected_grudge.get("event_kind", ""))
		var weight: int = ActionValue.to_int(selected_grudge.get("grudge_weight", 0))
		var auditor_name: String = str(auditor_record.get("display_name", ""))
		var institution_name: String = _get_institution_name(
			campaign_id, str(selected_grudge.get("institution_id", ""))
		)
		var template_values: Dictionary = {
			"auditor_name": auditor_name,
			"petitioner_name": petitioner_name,
			"relationship": relationship,
			"periods_ago": periods_ago,
			"assignment_name": assignment_name,
			"event_kind": event_kind.replace("_", " "),
			"institution_name": institution_name,
			"grudge_weight": weight,
		}
		var narrative: String = challenge.dynamic_narrative_template.format(template_values)
		if narrative.strip_edges().is_empty():
			break
		var encounter: Dictionary = {
			"grudge_id": str(selected_grudge.get("grudge_id", "")),
			"work_record_id": str(selected_grudge.get("work_record_id", "")),
			"petitioner_id": petitioner_def_id,
			"petitioner_actor_id": petitioner_actor_id,
			"petitioner_name": petitioner_name,
			"auditor_actor_id": auditor_actor_id,
			"auditor_name": auditor_name,
			"relationship": relationship,
			"assignment_id": str(assignment_id),
			"assignment_name": assignment_name,
			"periods_ago": periods_ago,
			"event_kind": event_kind,
			"grudge_weight": weight,
			"group_weight": ActionValue.to_int(selected_group.get("weight", 0)),
			"group_key": selected_group_key,
			"institution_id": str(selected_grudge.get("institution_id", "")),
			"institution_name": institution_name,
			"original_outcome": str(selected_grudge.get("outcome", "")),
			"original_consequence": str(selected_grudge.get("consequence", "")),
			"narrative": narrative,
		}
		result["eligible"] = true
		result["encounter"] = encounter
		break

	return result


# gdlint: enable=max-returns


func _resolve_relationship(
	campaign_id: String, auditor: Dictionary, petitioner: Dictionary, config: Dictionary
) -> String:
	var terms_value: Variant = config.get("relationship_terms", {})
	var terms: Dictionary = terms_value if terms_value is Dictionary else {}
	var institutional_relation: String = str(config.get("institutional_relationship_label", ""))
	var relationship: String = ""
	if not terms.is_empty() and not auditor.is_empty() and not petitioner.is_empty():
		var auditor_payload: Dictionary = _parse_dictionary(auditor.get("actor_payload_json", "{}"))
		var petitioner_payload: Dictionary = _parse_dictionary(
			petitioner.get("actor_payload_json", "{}")
		)
		var auditor_parent: String = str(auditor_payload.get("parent_actor_id", ""))
		var petitioner_parent: String = str(petitioner_payload.get("parent_actor_id", ""))
		if auditor_parent == str(petitioner.get("id", "")):
			relationship = str(terms.get("child", ""))
		elif petitioner_parent == str(auditor.get("id", "")):
			relationship = str(terms.get("parent", ""))
		elif not auditor_parent.is_empty() and auditor_parent == petitioner_parent:
			relationship = str(terms.get("sibling", ""))
		elif not auditor_parent.is_empty() and not petitioner_parent.is_empty():
			var auditor_parent_record: Dictionary = _ledger.get_actor(campaign_id, auditor_parent)
			var petitioner_parent_record: Dictionary = _ledger.get_actor(
				campaign_id, petitioner_parent
			)
			var auditor_grandparent: String = str(
				_parse_dictionary(auditor_parent_record.get("actor_payload_json", "{}")).get(
					"parent_actor_id", ""
				)
			)
			var petitioner_grandparent: String = str(
				_parse_dictionary(petitioner_parent_record.get("actor_payload_json", "{}")).get(
					"parent_actor_id", ""
				)
			)
			if not auditor_grandparent.is_empty() and auditor_grandparent == petitioner_parent:
				relationship = str(terms.get("nibling_of", ""))
			elif not petitioner_grandparent.is_empty() and petitioner_grandparent == auditor_parent:
				relationship = str(terms.get("avuncular_to", ""))
	return relationship if not relationship.is_empty() else institutional_relation


func _get_institution_name(campaign_id: String, institution_id: String) -> String:
	if institution_id.is_empty():
		return ""
	var rows: Array[Dictionary] = _database.query(
		"SELECT name FROM institutions WHERE campaign_id = ? AND id = ?;",
		[campaign_id, institution_id]
	)
	return str(rows[0].get("name", "")) if not rows.is_empty() else ""


func _grudge_priority_before(left: Variant, right: Variant) -> bool:
	var left_data: Dictionary = left if left is Dictionary else {}
	var right_data: Dictionary = right if right is Dictionary else {}
	var left_weight: int = ActionValue.to_int(left_data.get("grudge_weight", 0))
	var right_weight: int = ActionValue.to_int(right_data.get("grudge_weight", 0))
	if left_weight != right_weight:
		return left_weight > right_weight
	return str(left_data.get("grudge_id", "")) < str(right_data.get("grudge_id", ""))


func _parse_dictionary(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value
	var parsed: Variant = JSON.parse_string(str(value))
	return parsed if parsed is Dictionary else {}


func _campaign_actor_id(campaign_id: String, actor_definition_id: StringName) -> String:
	return campaign_id + "::" + str(actor_definition_id)


func _stable_id(campaign_id: String, work_record_id: String) -> String:
	var campaign_hash: String = campaign_id.sha256_text().substr(0, 12)
	var record_hash: String = work_record_id.sha256_text().substr(0, 24)
	return "%s-%s" % [campaign_hash, record_hash]


func _ready() -> bool:
	return _database != null and _database.is_open() and _ledger != null and _catalog != null
