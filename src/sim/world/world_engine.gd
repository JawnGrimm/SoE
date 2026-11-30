class_name WorldEngine
extends RefCounted

var _database: CampaignDB
var _catalog: ContentCatalog
var _grudge_engine: GrudgeEngine
var _grudge_ledger: GrudgeLedgerRepository
var _evaluator: ConditionEvaluator = ConditionEvaluator.new()


func configure(database: CampaignDB, catalog: ContentCatalog) -> bool:
	if database == null or not database.is_open() or catalog == null:
		return false
	_database = database
	_catalog = catalog
	_grudge_ledger = database.get_grudge_ledger_repository() as GrudgeLedgerRepository
	if _grudge_ledger == null:
		return false
	_grudge_engine = GrudgeEngine.new()
	return _grudge_engine.configure(database, catalog)


func create_actor(
	campaign_id: String,
	actor_id: String,
	display_name: String,
	actor_kind: String,
	lineage_id: String = "",
	parent_actor_id: String = "",
	actor_payload: Dictionary = {},
	lineage_role: String = ""
) -> bool:
	if not _ready() or actor_id.is_empty() or display_name.is_empty():
		return false
	var payload: Dictionary = actor_payload.duplicate(true)
	if not payload.has("generation_index"):
		payload["generation_index"] = 1
	if not parent_actor_id.is_empty():
		var parent_rows: Array[Dictionary] = _database.query(
			"SELECT lineage_id, actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
			[campaign_id, parent_actor_id]
		)
		if parent_rows.is_empty():
			return false
		var parent_lineage: String = str(parent_rows[0].get("lineage_id", ""))
		var parent_payload_value: Variant = JSON.parse_string(
			str(parent_rows[0].get("actor_payload_json", "{}"))
		)
		var parent_payload: Dictionary = (
			parent_payload_value if parent_payload_value is Dictionary else {}
		)
		payload["generation_index"] = (
			maxi(1, ActionValue.to_int(parent_payload.get("generation_index", 1))) + 1
		)
		if lineage_id.is_empty():
			lineage_id = parent_lineage
		payload["parent_actor_id"] = parent_actor_id
		payload["parent_lineage_id"] = parent_lineage
	if not lineage_id.is_empty():
		var lineage_rows: Array[Dictionary] = _database.query(
			"SELECT id FROM lineages WHERE campaign_id = ? AND id = ?;", [campaign_id, lineage_id]
		)
		if lineage_rows.is_empty():
			return false
	return (
		_database
		. execute(
			"""INSERT INTO actors(
			id, campaign_id, display_name, actor_kind, lineage_id, lineage_role,
			actor_payload_json
		) VALUES (?, ?, ?, ?, ?, ?, ?);""",
			[
				actor_id,
				campaign_id,
				display_name,
				actor_kind,
				lineage_id if not lineage_id.is_empty() else null,
				(
					lineage_role
					if not lineage_role.is_empty()
					else ("descendant" if not parent_actor_id.is_empty() else "")
				),
				JSON.stringify(payload),
			]
		)
	)


func _record_career_end_summary(campaign_id: String, actor_id: String, career_id: String) -> bool:
	var actor_rows: Array[Dictionary] = _database.query(
		"SELECT lineage_id, actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	var career_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT career_path, rank_value, career_state_json FROM careers
		WHERE campaign_id = ? AND id = ? AND actor_id = ?;""",
			[campaign_id, career_id, actor_id]
		)
	)
	if actor_rows.is_empty() or career_rows.is_empty():
		return false
	var actor_payload_value: Variant = JSON.parse_string(
		str(actor_rows[0].get("actor_payload_json", "{}"))
	)
	var actor_payload: Dictionary = actor_payload_value if actor_payload_value is Dictionary else {}
	var generation_index: int = maxi(
		1, ActionValue.to_int(actor_payload.get("generation_index", 1))
	)
	var career_state_value: Variant = JSON.parse_string(
		str(career_rows[0].get("career_state_json", "{}"))
	)
	var career_state: Dictionary = career_state_value if career_state_value is Dictionary else {}
	var record_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT COUNT(*) AS records, COALESCE(SUM(is_forged), 0) AS forgeries
		FROM work_records WHERE campaign_id = ? AND actor_id = ?;""",
			[campaign_id, actor_id]
		)
	)
	var record_summary: Dictionary = (
		record_rows[0] if not record_rows.is_empty() else {"records": 0, "forgeries": 0}
	)
	var epic_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT outcome, COUNT(*) AS count FROM epics
		WHERE campaign_id = ? AND actor_id = ? GROUP BY outcome;""",
			[campaign_id, actor_id]
		)
	)
	var active_epics: int = 0
	var completed_epics: int = 0
	for epic_row: Dictionary in epic_rows:
		var outcome: String = str(epic_row.get("outcome", ""))
		if outcome == "active":
			active_epics = ActionValue.to_int(epic_row.get("count", 0))
		elif outcome in ["completed", "resolved", "complete"]:
			completed_epics = ActionValue.to_int(epic_row.get("count", 0))
	var current_period: int = _database._get_campaign_period(campaign_id)
	var end_summary: Dictionary = {
		"status": str(career_state.get("status", "ended")),
		"final_rank": ActionValue.to_int(career_rows[0].get("rank_value", 0)),
		"career_path": str(career_rows[0].get("career_path", "")),
		"records": ActionValue.to_int(record_summary.get("records", 0)),
		"forgeries": ActionValue.to_int(record_summary.get("forgeries", 0)),
		"active_epics": active_epics,
		"completed_epics": completed_epics,
		"periods_served":
		maxi(0, current_period - ActionValue.to_int(actor_payload.get("career_start_period", 0))),
		"end_period": current_period,
	}
	actor_payload["generation_index"] = generation_index
	actor_payload["career_end_summary"] = end_summary
	if not _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(actor_payload), campaign_id, actor_id]
	):
		return false
	var lineage_id: String = str(actor_rows[0].get("lineage_id", ""))
	if lineage_id.is_empty():
		return true
	var lineage_rows: Array[Dictionary] = _database.query(
		"SELECT lineage_payload_json FROM lineages WHERE campaign_id = ? AND id = ?;",
		[campaign_id, lineage_id]
	)
	if lineage_rows.is_empty():
		return false
	var lineage_payload_value: Variant = JSON.parse_string(
		str(lineage_rows[0].get("lineage_payload_json", "{}"))
	)
	var lineage_payload: Dictionary = (
		lineage_payload_value if lineage_payload_value is Dictionary else {}
	)
	lineage_payload["generation_index"] = generation_index
	lineage_payload["last_predecessor_actor_id"] = actor_id
	lineage_payload["last_predecessor_generation_index"] = generation_index
	lineage_payload["last_career_end_summary"] = end_summary
	return _database.execute(
		"UPDATE lineages SET lineage_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(lineage_payload), campaign_id, lineage_id]
	)


func spawn_descendant_career(
	campaign_id: String, parent_actor_id: String, spec: Dictionary
) -> bool:
	var owns_transaction: bool = not _database._is_transaction_active()
	if owns_transaction and not _database.begin_transaction():
		return false
	var succeeded: bool = _spawn_descendant_career_in_transaction(
		campaign_id, parent_actor_id, spec
	)
	if not succeeded:
		if owns_transaction:
			_database.rollback_transaction()
		return false
	if owns_transaction and not _database.commit_transaction():
		_database.rollback_transaction()
		return false
	return true


# gdlint: disable=max-returns
func _spawn_descendant_career_in_transaction(
	campaign_id: String, parent_actor_id: String, spec: Dictionary
) -> bool:
	var parent_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT actor_kind, lineage_id, display_name, actor_payload_json
		FROM actors WHERE campaign_id = ? AND id = ?;""",
			[campaign_id, parent_actor_id]
		)
	)
	if parent_rows.is_empty():
		return false
	var parent_actor_payload_value: Variant = JSON.parse_string(
		str(parent_rows[0].get("actor_payload_json", "{}"))
	)
	var parent_actor_payload: Dictionary = (
		parent_actor_payload_value if parent_actor_payload_value is Dictionary else {}
	)
	var generation_index: int = maxi(
		1, ActionValue.to_int(parent_actor_payload.get("generation_index", 1))
	)
	var lineage_id: String = str(parent_rows[0].get("lineage_id", ""))
	var base_actor_id: String = str(spec.get("actor_id", "")).strip_edges()
	if base_actor_id.is_empty():
		base_actor_id = "%s_descendant" % parent_actor_id
	var descendant_id: String = base_actor_id
	var descendant_name: String = str(spec.get("display_name", ""))
	if lineage_id.is_empty() or descendant_name.is_empty():
		return false
	var suffix: int = 2
	while not (
		_database
		. query(
			"SELECT id FROM actors WHERE campaign_id = ? AND id = ?;", [campaign_id, descendant_id]
		)
		. is_empty()
	):
		descendant_id = "%s_%d" % [base_actor_id, suffix]
		suffix += 1
	var descendant_payload: Dictionary = {
		"generation_index": generation_index + 1,
		"parent_actor_id": parent_actor_id,
		"career_start_period": _database._get_campaign_period(campaign_id),
	}
	if not create_actor(
		campaign_id,
		descendant_id,
		descendant_name,
		str(spec.get("actor_kind", str(parent_rows[0].get("actor_kind", "person")))),
		lineage_id,
		parent_actor_id,
		descendant_payload
	):
		return false
	var inherited_location: String = _database._get_current_location(campaign_id, parent_actor_id)
	var location_inherited: bool = (
		inherited_location.is_empty()
		or _database._set_current_location(campaign_id, descendant_id, inherited_location)
	)
	var parent_career_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, career_path, rank_value, career_state_json FROM careers
			WHERE campaign_id = ? AND actor_id = ? ORDER BY rowid DESC LIMIT 1;""",
			[campaign_id, parent_actor_id]
		)
	)
	if parent_career_rows.is_empty():
		return false
	var parent_career_id: String = str(parent_career_rows[0].get("id", ""))
	if not _record_career_end_summary(campaign_id, parent_actor_id, parent_career_id):
		return false
	# Successors are fresh careers, not continuations of a predecessor's Day-1 onboarding.
	# Close transient parent files and gates in this transaction; no onboarding state is copied.
	var parent_career_state_value: Variant = JSON.parse_string(
		str(parent_career_rows[0].get("career_state_json", "{}"))
	)
	var parent_career_state: Dictionary = (
		parent_career_state_value if parent_career_state_value is Dictionary else {}
	)
	parent_career_state["open_files"] = []
	parent_career_state["current_docket"] = []
	parent_career_state["gate_curfew_active"] = false
	parent_career_state["pending_nabu_milestone"] = ""
	parent_career_state["pending_nabu_milestones"] = []
	if not _database.execute(
		"UPDATE careers SET career_state_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(parent_career_state), campaign_id, parent_career_id]
	):
		return false
	var lineage_rows: Array[Dictionary] = _database.query(
		"SELECT lineage_payload_json FROM lineages WHERE campaign_id = ? AND id = ?;",
		[campaign_id, lineage_id]
	)
	if lineage_rows.is_empty():
		return false
	var lineage_payload_value: Variant = JSON.parse_string(
		str(lineage_rows[0].get("lineage_payload_json", "{}"))
	)
	var lineage_payload: Dictionary = (
		lineage_payload_value if lineage_payload_value is Dictionary else {}
	)
	lineage_payload["generation_index"] = generation_index + 1
	lineage_payload["current_actor_id"] = descendant_id
	lineage_payload["last_predecessor_actor_id"] = parent_actor_id
	lineage_payload["last_predecessor_generation_index"] = generation_index
	if not _database.execute(
		"UPDATE lineages SET lineage_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(lineage_payload), campaign_id, lineage_id]
	):
		return false
	var requested_career_path: String = str(spec.get("career_path", "")).strip_edges()
	var career_path: StringName = StringName(
		(
			requested_career_path
			if not requested_career_path.is_empty()
			else str(parent_career_rows[0].get("career_path", ""))
		)
	)
	if _catalog.careers.get(career_path) == null:
		return false
	var career_id: String = "%s_career" % descendant_id
	var career_suffix: int = 2
	while not (
		_database
		. query(
			"SELECT id FROM careers WHERE campaign_id = ? AND id = ?;", [campaign_id, career_id]
		)
		. is_empty()
	):
		career_id = "%s_career_%d" % [descendant_id, career_suffix]
		career_suffix += 1
	var career_engine: CareerEngine = CareerEngine.new()
	var inventory_service: InventoryService = InventoryService.new()
	var career_definition: CareerDef = _catalog.careers.get(career_path)
	var descendant_era: EraDef = null
	if career_definition != null and not career_definition.available_era_ids.is_empty():
		descendant_era = _catalog.eras.get(career_definition.available_era_ids[0])
	var starter_items_value: Variant = (
		descendant_era.metadata.get("starting_items", []) if descendant_era != null else []
	)
	var descendant_starter_items: Array[Dictionary] = []
	if starter_items_value is Array:
		for starter_entry_value: Variant in starter_items_value:
			if not starter_entry_value is Dictionary:
				return false
			var starter_entry: Dictionary = starter_entry_value
			var starter_item_id: StringName = StringName(str(starter_entry.get("id", "")))
			var starter_item: ItemDef = _catalog.items.get(starter_item_id)
			if starter_item == null:
				return false
			if ActionValue.to_bool(starter_item.metadata.get("heirloom", false)):
				continue
			descendant_starter_items.append(starter_entry.duplicate(true))
	if not (
		location_inherited
		and career_engine.configure(_database, _catalog)
		and career_engine.create_career(campaign_id, career_id, descendant_id, career_path)
		and inventory_service.configure(_database, _catalog)
		and inventory_service.inherit_clean_starter(
			campaign_id, career_id, career_definition, true, descendant_starter_items
		)
	):
		return false
	var descendant_career: Dictionary = career_engine.get_career(campaign_id, career_id)
	var descendant_state: Dictionary = descendant_career.get("career_state", {})
	descendant_state["docket_period"] = _database._get_campaign_period(campaign_id)
	descendant_state["docket_history"] = {}
	descendant_state["current_docket"] = []
	descendant_state["docket_era_id"] = ""
	descendant_state["docket_institution_id"] = ""
	descendant_state["docket_location_id"] = ""
	if not career_engine.set_career_state_value(
		campaign_id, career_id, "docket_period", _database._get_campaign_period(campaign_id)
	):
		return false
	if not career_engine.set_career_state_value(campaign_id, career_id, "docket_history", {}):
		return false
	if not career_engine.set_career_state_value(campaign_id, career_id, "current_docket", []):
		return false
	if not inventory_service.transfer_heirlooms(campaign_id, parent_career_id, career_id, true):
		return false
	return true


# gdlint: enable=max-returns
func create_lineage(
	campaign_id: String,
	lineage_id: String,
	name: String,
	lineage_type: String,
	parent_lineage_id: String = ""
) -> bool:
	if not _ready() or lineage_id.is_empty() or name.is_empty():
		return false
	return (
		_database
		. execute(
			"""INSERT INTO lineages(
			id, campaign_id, name, lineage_type, parent_lineage_id
		) VALUES (?, ?, ?, ?, ?);""",
			[
				lineage_id,
				campaign_id,
				name,
				lineage_type,
				parent_lineage_id if not parent_lineage_id.is_empty() else null,
			]
		)
	)


func create_institution(
	campaign_id: String, institution_id: String, institution_def_id: StringName, era_id: StringName
) -> bool:
	if not _ready() or campaign_id.is_empty() or institution_id.is_empty():
		return false
	var definition: InstitutionDef = _catalog.institutions.get(institution_def_id)
	if definition == null or not definition.era_ids.has(era_id):
		return false
	var institution_payload: Dictionary = {"institution_def_id": str(institution_def_id)}
	if not (
		_database
		. execute(
			"""INSERT INTO institutions(
			id, campaign_id, name, institution_type, ownership_state_json,
			resource_state_json, institution_payload_json
		) VALUES (?, ?, ?, ?, '{}', ?, ?);""",
			[
				institution_id,
				campaign_id,
				definition.display_name,
				"institution",
				JSON.stringify(definition.starting_resources),
				JSON.stringify(institution_payload),
			]
		)
	):
		return false
	for key: Variant in definition.starting_resources:
		var resource_key: String = str(key)
		var quantity: Variant = definition.starting_resources[key]
		if not quantity is int and not quantity is float:
			return false
		if not set_resource(campaign_id, institution_id, resource_key, float(str(quantity))):
			return false
	return true


func set_actor_status(campaign_id: String, actor_id: String, status: String) -> bool:
	var rows: Array[Dictionary] = _database.query(
		"SELECT actor_payload_json FROM actors WHERE campaign_id = ? AND id = ?;",
		[campaign_id, actor_id]
	)
	if rows.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(str(rows[0]["actor_payload_json"]))
	var payload: Dictionary = parsed if parsed is Dictionary else {}
	payload["status"] = status
	return _database.execute(
		"UPDATE actors SET actor_payload_json = ? WHERE campaign_id = ? AND id = ?;",
		[JSON.stringify(payload), campaign_id, actor_id]
	)


func set_resource(
	campaign_id: String, institution_id: String, resource_key: String, quantity: float
) -> bool:
	if not _ready() or resource_key.is_empty():
		return false
	var existing: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
			[campaign_id, institution_id, resource_key]
		)
	)
	if existing.is_empty():
		var resource_id: String = _stable_id(
			"resource", [campaign_id, institution_id, resource_key]
		)
		if not (
			_database
			. execute(
				"""INSERT INTO institutional_resources(
				id, campaign_id, institution_id, resource_key, quantity
			) VALUES (?, ?, ?, ?, ?);""",
				[resource_id, campaign_id, institution_id, resource_key, quantity]
			)
		):
			return false
	else:
		if not (
			_database
			. execute(
				"""UPDATE institutional_resources SET quantity = ?
			WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
				[quantity, campaign_id, institution_id, resource_key]
			)
		):
			return false
	var resource_rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT resource_key, quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? ORDER BY resource_key;""",
			[campaign_id, institution_id]
		)
	)
	var resource_state: Dictionary = {}
	for row: Dictionary in resource_rows:
		resource_state[str(row["resource_key"])] = float(str(row["quantity"]))
	return (
		_database
		. execute(
			"""UPDATE institutions SET resource_state_json = ?
		WHERE campaign_id = ? AND id = ?;""",
			[JSON.stringify(resource_state), campaign_id, institution_id]
		)
	)


func apply_resource_deltas(campaign_id: String, institution_id: String, deltas: Dictionary) -> bool:
	if not _ready() or campaign_id.is_empty() or institution_id.is_empty():
		return false
	for key: Variant in deltas:
		var resource_key: String = str(key)
		var delta: Variant = deltas[key]
		if not delta is int and not delta is float:
			return false
		var current: float = get_resource(campaign_id, institution_id, resource_key)
		if current + float(str(delta)) < 0.0:
			return false
	for key: Variant in deltas:
		var resource_key: String = str(key)
		var current: float = get_resource(campaign_id, institution_id, resource_key)
		if not set_resource(
			campaign_id, institution_id, resource_key, current + float(str(deltas[key]))
		):
			return false
	return true


func get_resource(campaign_id: String, institution_id: String, resource_key: String) -> float:
	if not _ready():
		return 0.0
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ? AND resource_key = ?;""",
			[campaign_id, institution_id, resource_key]
		)
	)
	return float(str(rows[0]["quantity"])) if not rows.is_empty() else 0.0


func set_ownership(
	campaign_id: String,
	institution_id: String,
	owner_actor_id: String,
	owner_lineage_id: String,
	share: float
) -> bool:
	if not _ready() or (owner_actor_id.is_empty() and owner_lineage_id.is_empty()):
		return false
	if share < 0.0 or share > 1.0:
		return false
	var ownership_id: String = _stable_id(
		"ownership", [campaign_id, institution_id, owner_actor_id, owner_lineage_id]
	)
	if not (
		_database
		. execute(
			"""INSERT OR REPLACE INTO institutional_ownerships(
			id, campaign_id, institution_id, owner_actor_id, owner_lineage_id,
			ownership_share, ownership_payload_json
		) VALUES (?, ?, ?, ?, ?, ?, '{}');""",
			[
				ownership_id,
				campaign_id,
				institution_id,
				owner_actor_id if not owner_actor_id.is_empty() else null,
				owner_lineage_id if not owner_lineage_id.is_empty() else null,
				share,
			]
		)
	):
		return false
	var owners: Array[Dictionary] = (
		_database
		. query(
			"""SELECT owner_actor_id, owner_lineage_id, ownership_share
		FROM institutional_ownerships WHERE campaign_id = ? AND institution_id = ?;""",
			[campaign_id, institution_id]
		)
	)
	return (
		_database
		. execute(
			"""UPDATE institutions SET ownership_state_json = ?
		WHERE campaign_id = ? AND id = ?;""",
			[JSON.stringify(owners), campaign_id, institution_id]
		)
	)


func evaluate_challenge_triggers(
	campaign_id: String, era_id: StringName, context: Dictionary
) -> Array[String]:
	var created: Array[String] = []
	if not _ready():
		return created
	for definition: ChallengeDef in _catalog.challenges.values():
		if not definition.era_ids.has(era_id):
			continue
		var challenge_context: Dictionary = context.duplicate(true)
		var encounter: Dictionary = {}
		var current_period: int = maxi(0, ActionValue.to_int(context.get("clock_period", 0)))
		var grudge_config_value: Variant = definition.metadata.get("grudge_ledger", {})
		var grudge_config: Dictionary = (
			grudge_config_value if grudge_config_value is Dictionary else {}
		)
		var minimum_period: int = maxi(
			ActionValue.to_int(definition.metadata.get("minimum_trigger_period", 0)),
			ActionValue.to_int(grudge_config.get("minimum_period", 0))
		)
		var minimum_record_count: int = maxi(
			ActionValue.to_int(definition.metadata.get("minimum_record_count", 0)),
			ActionValue.to_int(grudge_config.get("minimum_record_count", 0))
		)
		if (
			current_period < minimum_period
			or ActionValue.to_int(context.get("record_count", 0)) < minimum_record_count
		):
			continue
		if not definition.dynamic_narrative_template.strip_edges().is_empty():
			var grudge_state: Dictionary = _grudge_engine.prepare_encounter(
				campaign_id, era_id, definition, current_period
			)
			challenge_context["grudge_eligible"] = ActionValue.to_bool(
				grudge_state.get("eligible", false)
			)
			challenge_context["recent_grudge_weight"] = ActionValue.to_int(
				grudge_state.get("recent_grudge_weight", 0)
			)
			challenge_context["cumulative_audit_heat"] = ActionValue.to_int(
				grudge_state.get("cumulative_audit_heat", 0)
			)
			challenge_context["audit_heat"] = challenge_context["cumulative_audit_heat"]
			challenge_context["outstanding_grudge_count"] = ActionValue.to_int(
				grudge_state.get("outstanding_grudge_count", 0)
			)
			var encounter_value: Variant = grudge_state.get("encounter", {})
			if encounter_value is Dictionary:
				encounter = encounter_value
		var result: Dictionary = _evaluator.evaluate_boolean(
			definition.trigger_expr, challenge_context
		)
		if not _as_bool(result.get("ok", false)) or not _as_bool(result.get("value", false)):
			continue
		var actor_id: String = str(context.get("actor_id", ""))
		var institution_id: String = str(context.get("institution_id", ""))
		var source_work_record_id: String = str(context.get("source_work_record_id", ""))
		if actor_id.is_empty() or source_work_record_id.is_empty():
			continue
		var definition_pattern: String = "%" + '"definition_id":"' + str(definition.id) + '"%'
		var repeatable: bool = _as_bool(definition.metadata.get("repeatable", false))
		var existing: Array[Dictionary] = []
		if repeatable:
			existing = (
				_database
				. query(
					"""SELECT id FROM challenges
				WHERE campaign_id = ? AND payload_json LIKE ?
				AND source_work_record_id = ? LIMIT 1;""",
					[campaign_id, definition_pattern, source_work_record_id]
				)
			)
		else:
			existing = (
				_database
				. query(
					"""SELECT id FROM challenges
				WHERE campaign_id = ? AND payload_json LIKE ? LIMIT 1;""",
					[campaign_id, definition_pattern]
				)
			)
		if not existing.is_empty():
			continue
		var cooldown_periods: int = maxi(
			0, ActionValue.to_int(definition.metadata.get("repeat_cooldown_periods", 0))
		)
		if not definition.dynamic_narrative_template.strip_edges().is_empty():
			cooldown_periods = maxi(
				cooldown_periods,
				ActionValue.to_int(grudge_config.get("repeat_cooldown_periods", 0))
			)
		if repeatable and cooldown_periods > 0:
			var previous_rows: Array[Dictionary] = (
				_database
				. query(
					"""SELECT payload_json FROM challenges
				WHERE campaign_id = ? AND payload_json LIKE ?
				ORDER BY created_tick DESC, id DESC LIMIT 1;""",
					[campaign_id, definition_pattern]
				)
			)
			if not previous_rows.is_empty():
				var previous_payload: Variant = JSON.parse_string(
					str(previous_rows[0].get("payload_json", "{}"))
				)
				var previous_payload_data: Dictionary = (
					previous_payload if previous_payload is Dictionary else {}
				)
				if not previous_payload_data.is_empty():
					var previous_period: int = ActionValue.to_int(
						previous_payload_data.get("created_period", -1)
					)
					if previous_period >= 0 and current_period - previous_period < cooldown_periods:
						continue
		var challenge_id: String = _stable_id(
			"challenge", [campaign_id, str(definition.id), source_work_record_id]
		)
		var payload: Dictionary = {
			"definition_id": str(definition.id),
			"era_id": str(era_id),
			"source_work_record_id": source_work_record_id,
			"created_period": current_period,
		}
		if not encounter.is_empty():
			encounter["challenge_definition_id"] = str(definition.id)
			payload["encounter"] = encounter.duplicate(true)
			payload["grudge_id"] = str(encounter.get("grudge_id", ""))
		var inserted: bool = (
			_database
			. execute(
				"""INSERT INTO challenges(
			id, campaign_id, actor_id, source_work_record_id, status, created_tick,
			institution_id, conditions_json, payload_json
		) VALUES (?, ?, ?, ?, 'open', ?, ?, '[]', ?);""",
				[
					challenge_id,
					campaign_id,
					actor_id,
					source_work_record_id,
					_as_int(context.get("clock_tick", 0)),
					institution_id if not institution_id.is_empty() else null,
					JSON.stringify(payload),
				]
			)
		)
		if inserted:
			if not encounter.is_empty():
				var grudge_id: String = str(encounter.get("grudge_id", ""))
				if not _grudge_ledger.link_grudge_to_challenge(
					campaign_id, grudge_id, challenge_id
				):
					_database.execute(
						"DELETE FROM challenges WHERE campaign_id = ? AND id = ?;",
						[campaign_id, challenge_id]
					)
					continue
			created.append(challenge_id)
	return created


func evaluate_epic_starts(
	campaign_id: String, era_id: StringName, context: Dictionary, source_challenge_id: String
) -> Array[String]:
	var created: Array[String] = []
	if not _ready():
		return created
	var epic_context: Dictionary = _context_with_audit_heat(campaign_id, context)
	for definition: EpicDef in _catalog.epics.values():
		if not definition.era_ids.has(era_id):
			continue
		var result: Dictionary = _evaluator.evaluate_boolean(
			definition.start_condition_expr, epic_context
		)
		if not _as_bool(result.get("ok", false)) or not _as_bool(result.get("value", false)):
			continue
		# One campaign has one Epic instance per authored definition. Use its
		# deterministic primary key, not serialized JSON or source-challenge text.
		var epic_id: String = _stable_id("epic", [campaign_id, str(definition.id)])
		var existing: Array[Dictionary] = _database.query(
			"SELECT id FROM epics WHERE campaign_id = ? AND id = ? LIMIT 1;", [campaign_id, epic_id]
		)
		if not existing.is_empty():
			continue
		var actor_id: String = str(context.get("actor_id", ""))
		if actor_id.is_empty():
			continue
		var state: Dictionary = {"definition_id": str(definition.id), "stage_index": 0}
		if not (
			_database
			. execute(
				"""INSERT INTO epics(
				id, campaign_id, actor_id, source_challenge_id, title, outcome,
				created_tick, stages_json, state_json
			) VALUES (?, ?, ?, ?, ?, 'active', ?, '[]', ?);""",
				[
					epic_id,
					campaign_id,
					actor_id,
					source_challenge_id if not source_challenge_id.is_empty() else null,
					definition.display_name,
					_as_int(context.get("clock_tick", 0)),
					JSON.stringify(state),
				]
			)
		):
			continue
		var stage_index: int = 0
		for stage: Dictionary in definition.stages:
			var stage_id: String = _stable_id("epic-stage", [epic_id, str(stage.get("id", ""))])
			var stage_status: String = "active" if stage_index == 0 else "pending"
			if not (
				_database
				. execute(
					"""INSERT INTO epic_stages(
					id, campaign_id, epic_id, stage_key, stage_order,
					stage_status, stage_payload_json
				) VALUES (?, ?, ?, ?, ?, ?, ?);""",
					[
						stage_id,
						campaign_id,
						epic_id,
						str(stage.get("id", "")),
						stage_index,
						stage_status,
						JSON.stringify(stage),
					]
				)
			):
				return created
			stage_index += 1
		created.append(epic_id)
	return created


func advance_epics(campaign_id: String, context: Dictionary) -> Array[Dictionary]:
	var advanced: Array[Dictionary] = []
	if not _ready():
		return advanced
	var epic_context: Dictionary = _context_with_audit_heat(campaign_id, context)
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT id, actor_id, state_json FROM epics
		WHERE campaign_id = ? AND outcome = 'active' ORDER BY created_tick, id;""",
			[campaign_id]
		)
	)
	for row: Dictionary in rows:
		var state_value: Variant = JSON.parse_string(str(row["state_json"]))
		if not state_value is Dictionary:
			continue
		var state: Dictionary = state_value
		var definition_id: StringName = StringName(str(state.get("definition_id", "")))
		var definition: EpicDef = _catalog.epics.get(definition_id)
		if definition == null:
			continue
		var stage_index: int = _as_int(state.get("stage_index", 0))
		if stage_index < 0 or stage_index >= definition.stages.size():
			continue
		var stage: Dictionary = definition.stages[stage_index]
		var expression: String = str(stage.get("advance_expr", ""))
		if expression.is_empty():
			continue
		var result: Dictionary = _evaluator.evaluate_boolean(expression, epic_context)
		if not _as_bool(result.get("ok", false)) or not _as_bool(result.get("value", false)):
			continue
		var stage_rows: Array[Dictionary] = (
			_database
			. query(
				"""SELECT id, stage_payload_json FROM epic_stages
			WHERE campaign_id = ? AND epic_id = ? AND stage_order = ?;""",
				[campaign_id, str(row["id"]), stage_index]
			)
		)
		if stage_rows.is_empty():
			continue
		var completed_payload_value: Variant = JSON.parse_string(
			str(stage_rows[0].get("stage_payload_json", "{}"))
		)
		var completed_payload: Dictionary = (
			completed_payload_value
			if completed_payload_value is Dictionary
			else stage.duplicate(true)
		)
		var completion_effects_value: Variant = stage.get("effects", {})
		var completion_effects: Dictionary = (
			completion_effects_value if completion_effects_value is Dictionary else {}
		)
		completed_payload["completed_tick"] = _as_int(context.get("clock_tick", 0))
		completed_payload["completed_period"] = _as_int(context.get("clock_period", 0))
		completed_payload["recorded_outcome"] = str(
			completion_effects.get("outcome", "stage completed")
		)
		completed_payload["recorded_consequence"] = str(completion_effects.get("consequence", ""))
		if not (
			_database
			. execute(
				"UPDATE epic_stages SET stage_status = 'completed', stage_payload_json = ? WHERE id = ?;",
				[JSON.stringify(completed_payload), str(stage_rows[0]["id"])]
			)
		):
			continue
		stage_index += 1
		state["stage_index"] = stage_index
		var updated: bool = false
		if stage_index >= definition.stages.size():
			updated = _database.execute(
				"UPDATE epics SET outcome = 'completed', state_json = ? WHERE id = ?;",
				[JSON.stringify(state), str(row["id"])]
			)
		else:
			var next_stage_rows: Array[Dictionary] = (
				_database
				. query(
					"""SELECT id FROM epic_stages
				WHERE campaign_id = ? AND epic_id = ? AND stage_order = ?;""",
					[campaign_id, str(row["id"]), stage_index]
				)
			)
			if next_stage_rows.is_empty():
				continue
			if not _database.execute(
				"UPDATE epic_stages SET stage_status = 'active' WHERE id = ?;",
				[str(next_stage_rows[0]["id"])]
			):
				continue
			updated = _database.execute(
				"UPDATE epics SET state_json = ? WHERE id = ?;",
				[JSON.stringify(state), str(row["id"])]
			)
		if updated:
			var stage_effects_value: Variant = stage.get("effects", {})
			var stage_effects: Dictionary = (
				stage_effects_value if stage_effects_value is Dictionary else {}
			)
			(
				advanced
				. append(
					{
						"epic_id": str(row["id"]),
						"actor_id": str(row["actor_id"]),
						"effects": stage_effects.duplicate(true),
					}
				)
			)
	return advanced


func _context_with_audit_heat(campaign_id: String, context: Dictionary) -> Dictionary:
	var enriched_context: Dictionary = context.duplicate(true)
	var audit_heat: int = _grudge_ledger.get_cumulative_audit_heat(campaign_id)
	enriched_context["cumulative_audit_heat"] = audit_heat
	enriched_context["audit_heat"] = audit_heat
	return enriched_context


func _stable_id(prefix: String, parts: Array) -> String:
	var source: String = prefix + "|" + "|".join(PackedStringArray(parts))
	return "%s-%s" % [prefix, source.sha256_text().substr(0, 24)]


func _ready() -> bool:
	return _database != null and _database.is_open() and _catalog != null and _grudge_engine != null


func _as_int(value: Variant) -> int:
	return int(str(value))


func _as_bool(value: Variant) -> bool:
	var normalized: String = str(value).to_lower()
	return normalized == "true" or normalized == "1"
