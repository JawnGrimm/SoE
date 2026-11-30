class_name NpcGeneratorService
extends RefCounted


func generate_minor_actor(
	campaign_id: String, era: EraDef, location_id: String, role_hint: String = ""
) -> Dictionary:
	if campaign_id.is_empty() or era == null:
		return {}
	var campaign_rows: Array[Dictionary] = CampaignDB.new().query(
		"SELECT rng_seed FROM campaigns WHERE id = ?;", [campaign_id]
	)
	var seed: int = 0
	if not campaign_rows.is_empty():
		seed = int(str(campaign_rows[0].get("rng_seed", 0)))
	var period_rows: Array[Dictionary] = []
	var rng: SimRng = SimRng.new()
	var period: int = 0
	# The stable identity seed is independent of call order, so the same
	# campaign/period/location/role produces the same citizen.
	var identity: String = "%s|%s|%d|%s|%s" % [
		campaign_id, str(era.id), period, location_id, role_hint
	]
	rng.seed_rng(seed ^ (identity.hash() & 0x7fffffff))
	var male: Array = _pool(era, "minor_npc_names_male")
	var female: Array = _pool(era, "minor_npc_names_female")
	var names: Array = male + female
	var trades: Array = _pool(era, "minor_npc_trades")
	var districts: Array = _pool(era, "minor_npc_districts")
	var dispositions: Array = _pool(era, "minor_npc_dispositions")
	if names.is_empty() or trades.is_empty() or districts.is_empty() or dispositions.is_empty():
		return {}
	var display_name: String = str(names[rng.next_int(0, names.size() - 1)])
	var trade: String = role_hint if not role_hint.is_empty() else str(trades[rng.next_int(0, trades.size() - 1)])
	var district: String = location_id if not location_id.is_empty() else str(districts[rng.next_int(0, districts.size() - 1)])
	var disposition: String = str(dispositions[rng.next_int(0, dispositions.size() - 1)])
	var actor_id: String = "actor_minor_%s" % str(abs(identity.hash()))
	return {
		"id": actor_id,
		"display_name": display_name,
		"actor_kind": "minor_citizen",
		"lineage_id": "",
		"lineage_role": trade,
		"role_keys": [trade],
		"metadata": {
			"generated_minor": true,
			"era_id": str(era.id),
			"trade": trade,
			"district": district,
			"disposition": disposition,
			"location_id": location_id,
		},
	}


func _pool(era: EraDef, key: String) -> Array:
	var value: Variant = era.metadata.get(key, [])
	return value if value is Array else []
