class_name SlipGeneratorService
extends RefCounted

var _database: CampaignDB
var _npc_generator: NpcGeneratorService = NpcGeneratorService.new()


func configure(database: CampaignDB) -> bool:
	if database == null or not database.is_open():
		return false
	_database = database
	return _npc_generator.configure(database)


func generate_dynamic_slips(
	campaign_id: String, era: EraDef, institution_id: String, location_id: String, period: int
) -> Array[AssignmentDef]:
	var result: Array[AssignmentDef] = []
	if _database == null or era == null or campaign_id.is_empty() or institution_id.is_empty():
		return result
	var stock: Dictionary = _stockpile(campaign_id, institution_id)
	var grain: int = int(round(float(stock.get("grain", 0.0))))
	var beer: int = int(round(float(stock.get("beer", 0.0))))
	var silver: int = int(round(float(stock.get("silver", 0.0))))
	var seed_rows: Array[Dictionary] = _database.query(
		"SELECT rng_seed FROM campaigns WHERE id = ?;", [campaign_id]
	)
	var seed: int = int(str(seed_rows[0].get("rng_seed", 0))) if not seed_rows.is_empty() else 0
	var rng: SimRng = SimRng.new()
	rng.seed_rng(seed ^ (("%s|%s|%s|%d" % [campaign_id, institution_id, location_id, period]).hash() & 0x7fffffff))
	var scarcity_weight: int = 2 if grain < 12 else 1
	var categories: Array[String] = ["intake", "ration", "labor", "market"]
	for category: String in categories:
		if category == "ration" and rng.next_int(1, 4) > scarcity_weight:
			continue
		var minor: Dictionary = _npc_generator.generate_minor_actor(
			campaign_id, era, location_id, _trade_for(category, rng, era)
		)
		var slip_def: AssignmentDef = _make_slip(
			campaign_id, era, institution_id, location_id, period, category,
			grain, beer, silver, minor
		)
		if slip_def != null:
			result.append(slip_def)
	return result


func _stockpile(campaign_id: String, institution_id: String) -> Dictionary:
	var rows: Array[Dictionary] = _database.query(
		"""SELECT resource_key, quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ?;""",
		[campaign_id, institution_id]
	)
	var stock: Dictionary = {"grain": 0.0, "beer": 0.0, "clay": 0.0, "reed": 0.0, "silver": 0.0}
	for row: Dictionary in rows:
		stock[str(row.get("resource_key", ""))] = float(str(row.get("quantity", 0.0)))
	return stock


func _trade_for(category: String, rng: SimRng, era: EraDef) -> String:
	var pool_value: Variant = era.metadata.get("minor_npc_trades", [])
	var pool: Array = pool_value if pool_value is Array else []
	if pool.is_empty():
		return "porter"
	return str(pool[rng.next_int(0, pool.size() - 1)])


func _make_slip(
	campaign_id: String, era: EraDef, institution_id: String, location_id: String,
	period: int, category: String, grain: int, beer: int, silver: int, minor: Dictionary
) -> AssignmentDef:
	var actor_id: String = str(minor.get("id", ""))
	if actor_id.is_empty():
		return null
	var assignment: AssignmentDef = AssignmentDef.new()
	assignment.id = StringName("dynamic_%s_%d_%s" % [category, period, str(location_id.hash() & 0x7fffffff)])
	assignment.display_name = _display_name(category, grain, beer, silver)
	assignment.era_ids = [era.id]
	assignment.allowed_actions = [&"stamp", &"ally", &"silence"]
	assignment.size = &"slip"
	assignment.deadline_periods = 0
	assignment.base_exposure_risk = 0.05
	assignment.precondition_expr = "true"
	assignment.metadata = {
		"dynamic_slip": true,
		"generated_period": period,
		"generated_location_id": location_id,
		"petitioner_id": actor_id,
		"petitioner_name": str(minor.get("display_name", "Citizen")),
		"minor_actor": minor,
		"document_type": "dynamic_%s_slip" % category,
		"case_brief": _brief(category, grain, beer, silver),
		"theme": "living institutional economy",
		"cooldown_periods": 0,
		"pay_profile": "quartermaster_supplies",
		"location_ids": [location_id],
	}
	var intake_resource: String = "grain" if grain <= beer or beer <= 0 else "beer"
	var intake_amount: int = 4 if intake_resource == "grain" else 3
	var ration_resource: String = "grain" if grain > 0 else "beer"
	var ration_amount: int = 1 if ration_resource == "beer" else 2
	var stamp_effects: Dictionary = {}
	if category == "intake":
		stamp_effects = {"resource_deltas": {intake_resource: intake_amount}, "outcome": "intake accepted", "consequence": "The stores accept the measured delivery; the next tally will have to account for it."}
	elif category == "ration":
		stamp_effects = {"resource_deltas": {ration_resource: -ration_amount}, "outcome": "ration appeal granted", "consequence": "A measured portion leaves the institution's stores for a household in need."}
	elif category == "labor":
		stamp_effects = {"outcome": "labor call recorded", "consequence": "Workers are assigned to clear the canal silt before the next inspection.", "record_tags": ["canal_labor_call"]}
	else:
		stamp_effects = {"resource_deltas": {"silver": -1, "grain": 1}, "outcome": "market settlement", "consequence": "The tab is settled in barley rather than silver; the merchant will remember the rate."}
	assignment.action_outcomes = {
		"stamp": {"official": stamp_effects, "hidden": {"record_tags": ["dynamic_slip_resolved"]}},
		"ally": {"official": {"outcome": "petition adjusted", "consequence": "The petitioner receives a smaller or deferred allowance.", "record_tags": ["petition_adjusted"]}, "hidden": {"actor_attribute_deltas": {"patronage": 1}}},
		"silence": {"official": {"outcome": "petition held", "consequence": "The docket is held for a later review.", "record_tags": ["institutional_delay"]}, "hidden": {"record_tags": ["audit_attention"]}},
	}
	return assignment


func _display_name(category: String, grain: int, beer: int, silver: int) -> String:
	match category:
		"intake":
			return "Commodity Intake Tally"
		"ration":
			return "Ration / Sustenance Appeal"
		"labor":
			return "Labor / Exemption Call"
		"market":
			return "Market / Tab Settlement"
	return "Institutional Slip"


func _brief(category: String, grain: int, beer: int, silver: int) -> String:
	match category:
		"intake":
			return "A delivery must be tallied against the live storehouse stock. Grain: %d; beer: %d." % [grain, beer]
		"ration":
			return "A household asks for sustenance from a storehouse holding %d grain and %d beer." % [grain, beer]
		"labor":
			return "The canal needs silt clearance; the institution must call or exempt labor."
		"market":
			return "A merchant asks to settle a tab between barley and silver. Stock: %d grain, %d silver." % [grain, silver]
	return "A local institutional matter requires a ruling."
