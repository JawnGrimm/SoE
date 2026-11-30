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
	var grain: int = ActionValue.to_int(ActionValue.to_float(stock.get("grain", 0.0)))
	var beer: int = ActionValue.to_int(ActionValue.to_float(stock.get("beer", 0.0)))
	var seed_rows: Array[Dictionary] = _database.query(
		"SELECT rng_seed FROM campaigns WHERE id = ?;", [campaign_id]
	)
	var seed: int = int(str(seed_rows[0].get("rng_seed", 0))) if not seed_rows.is_empty() else 0
	var seed_key: String = "%s|%s|%s|%d" % [campaign_id, institution_id, location_id, period]
	var rng: SimRng = SimRng.new()
	rng.seed_rng(seed ^ (seed_key.hash() & 0x7fffffff))
	var ration_chance: int = 2 if grain < 12 else 1
	for category: String in ["intake", "ration", "labor", "market"]:
		if category == "ration":
			if grain < 1 and beer < 1:
				continue
			if rng.next_int(1, 4) > ration_chance:
				continue
		var trade: String = _trade_for(rng, era)
		var minor: Dictionary = _npc_generator.generate_minor_actor(
			campaign_id, era, location_id, trade
		)
		var slip: AssignmentDef = _make_slip(
			campaign_id, era, location_id, period, category, stock, minor, rng
		)
		if slip != null:
			result.append(slip)
	return result


func _stockpile(campaign_id: String, institution_id: String) -> Dictionary:
	var stock: Dictionary = {"grain": 0.0, "beer": 0.0, "clay": 0.0, "reed": 0.0, "silver": 0.0}
	var rows: Array[Dictionary] = (
		_database
		. query(
			"""SELECT resource_key, quantity FROM institutional_resources
		WHERE campaign_id = ? AND institution_id = ?;""",
			[campaign_id, institution_id]
		)
	)
	for row: Dictionary in rows:
		stock[str(row.get("resource_key", ""))] = ActionValue.to_float(row.get("quantity", 0.0))
	return stock


func _trade_for(rng: SimRng, era: EraDef) -> String:
	var pool_value: Variant = era.metadata.get("minor_npc_trades", [])
	var pool: Array = pool_value if pool_value is Array else []
	if pool.is_empty():
		return "porter"
	return str(pool[rng.next_int(0, pool.size() - 1)])


func _make_slip(
	campaign_id: String,
	era: EraDef,
	location_id: String,
	period: int,
	category: String,
	stock: Dictionary,
	minor: Dictionary,
	rng: SimRng
) -> AssignmentDef:
	var actor_id: String = str(minor.get("id", ""))
	if actor_id.is_empty():
		return null
	var grain: int = ActionValue.to_int(ActionValue.to_float(stock.get("grain", 0.0)))
	var beer: int = ActionValue.to_int(ActionValue.to_float(stock.get("beer", 0.0)))
	var silver: int = ActionValue.to_int(ActionValue.to_float(stock.get("silver", 0.0)))
	var assignment: AssignmentDef = AssignmentDef.new()
	assignment.id = StringName(
		(
			"dynamic_%s_%s_%d_%s"
			% [
				str(campaign_id.hash() & 0x7fffffff),
				category,
				period,
				str(location_id.hash() & 0x7fffffff)
			]
		)
	)
	assignment.display_name = _display_name(category)
	assignment.era_ids = [era.id]
	assignment.allowed_actions = [&"stamp", &"ally", &"silence"]
	assignment.size = &"slip"
	assignment.base_exposure_risk = 0.05
	assignment.precondition_expr = "true"
	assignment.metadata = {
		"dynamic_slip": true,
		"generated_campaign_id": campaign_id,
		"dynamic_category": category,
		"generated_period": period,
		"generated_location_id": location_id,
		"petitioner_id": actor_id,
		"petitioner_name": str(minor.get("display_name", "Citizen")),
		"minor_actor": minor,
		"document_type": "dynamic_%s_slip" % category,
		"case_brief": _brief(category, grain, beer, silver),
		"stockpile_snapshot": stock.duplicate(true),
		"theme": "living institutional economy",
		"cooldown_periods": 0,
		"pay_profile": "quartermaster_supplies",
		"location_ids": [location_id],
	}
	var resource_deltas: Dictionary = {}
	var intake_resource: String = ""
	var intake_amount: int = 0
	match category:
		"intake":
			if grain <= beer or beer <= 0:
				intake_resource = "grain"
				intake_amount = rng.next_int(3, 6)
			else:
				intake_resource = "beer"
				intake_amount = rng.next_int(2, 4)
			resource_deltas[intake_resource] = intake_amount
			assignment.metadata["intake_resource"] = intake_resource
			assignment.metadata["intake_amount"] = intake_amount
		"ration":
			if grain >= 1:
				var ration_amount: int = rng.next_int(1, mini(2, grain))
				resource_deltas["grain"] = -ration_amount
				assignment.precondition_expr = "res_grain >= %d" % ration_amount
			else:
				resource_deltas["beer"] = -1
				assignment.precondition_expr = "res_beer >= 1"
		"market":
			resource_deltas = {"silver": -1, "grain": 1}
			assignment.precondition_expr = "res_silver >= 1 and res_grain >= 1"
	var stamp_effects: Dictionary = {}
	var ally_effects: Dictionary = {}
	var silence_effects: Dictionary = {}
	match category:
		"intake":
			stamp_effects = {
				"resource_deltas": resource_deltas,
				"outcome": "intake accepted",
				"consequence": "The stores accept the measured delivery."
			}
			var short_amount: int = maxi(1, intake_amount - 2)
			ally_effects = {
				"resource_deltas": {intake_resource: short_amount},
				"outcome": "short-weighted intake",
				"consequence":
				"The delivery is short-weighted; the missing measure is blamed on the basket.",
				"record_tags": ["short_weighted_intake", "audit_attention"]
			}
			var spoiled: bool = ActionValue.to_float(stock.get(intake_resource, 0.0)) >= 1.0
			silence_effects = {
				"resource_deltas": {intake_resource: -1} if spoiled else {},
				"outcome": "moisture rot recorded",
				"consequence":
				(
					"One unit is lost to damp rot before the stores can account for it."
					if spoiled
					else "A damp delivery is rejected before it enters the stores."
				),
				"record_tags": ["moisture_rot", "audit_attention"]
			}
		"ration":
			stamp_effects = {
				"resource_deltas": resource_deltas,
				"outcome": "ration appeal granted",
				"consequence":
				"A measured portion leaves the institution's stores for a household in need."
			}
			ally_effects = {
				"outcome": "ration adjusted",
				"consequence": "The petitioner receives a smaller or deferred allowance.",
				"record_tags": ["petition_adjusted"]
			}
			silence_effects = {
				"outcome": "ration held",
				"consequence": "The appeal remains unresolved until a later review.",
				"record_tags": ["institutional_delay"]
			}
		"labor":
			stamp_effects = {
				"outcome": "labor call recorded",
				"consequence":
				"Workers are assigned to clear the canal silt before the next inspection.",
				"record_tags": ["canal_labor_call"]
			}
			ally_effects = {
				"outcome": "worker exempted",
				"consequence": "The named worker is excused from the canal clearance call.",
				"record_tags": ["labor_exemption"]
			}
			silence_effects = {
				"outcome": "labor call deferred",
				"consequence": "The clearance call is held for the next docket.",
				"record_tags": ["labor_deferred"]
			}
		"market":
			stamp_effects = {
				"resource_deltas": resource_deltas,
				"outcome": "market settlement",
				"consequence": "The tab is settled in barley rather than silver."
			}
			ally_effects = {
				"outcome": "market tab deferred",
				"consequence":
				"The merchant accepts a deferred settlement rather than immediate silver.",
				"record_tags": ["market_deferred"]
			}
			silence_effects = {
				"outcome": "market dispute held",
				"consequence": "The tab remains unsettled and the merchant returns to the docket.",
				"record_tags": ["market_dispute"]
			}
	assignment.action_outcomes = {
		"stamp": {"official": stamp_effects, "hidden": {"record_tags": ["dynamic_slip_resolved"]}},
		"ally": {"official": ally_effects, "hidden": {"actor_attribute_deltas": {"patronage": 1}}},
		"silence": {"official": silence_effects, "hidden": {"record_tags": ["audit_attention"]}}
	}
	return assignment


func _display_name(category: String) -> String:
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
			return (
				"A delivery must be tallied against live stock: grain %d, beer %d." % [grain, beer]
			)
		"ration":
			return (
				"A household asks for sustenance from stores holding %d grain and %d beer."
				% [grain, beer]
			)
		"labor":
			return "The canal needs silt clearance; the institution must call or exempt labor."
		"market":
			return (
				"A merchant asks to settle a tab between barley and silver. Stock: %d grain, %d silver."
				% [grain, silver]
			)
	return "A local institutional matter requires a ruling."
