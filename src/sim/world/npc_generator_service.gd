class_name NpcGeneratorService
extends RefCounted

var _database: CampaignDB


func configure(database: CampaignDB) -> bool:
	if database == null or not database.is_open():
		return false
	_database = database
	return true


func generate_minor_actor(
	campaign_id: String, era: EraDef, location_id: String, role_hint: String = ""
) -> Dictionary:
	if _database == null or campaign_id.is_empty() or era == null:
		return {}
	var campaign_rows: Array[Dictionary] = _database.query(
		"SELECT rng_seed FROM campaigns WHERE id = ?;", [campaign_id]
	)
	var seed: int = (
		int(str(campaign_rows[0].get("rng_seed", 0))) if not campaign_rows.is_empty() else 0
	)
	var identity: String = "%s|%s|%s|%s" % [campaign_id, str(era.id), location_id, role_hint]
	var rng: SimRng = SimRng.new()
	rng.seed_rng(seed ^ (identity.hash() & 0x7fffffff))
	var male: Array = _pool(era, "minor_npc_names_male")
	var female: Array = _pool(era, "minor_npc_names_female")
	var names: Array = male if rng.next_int(0, 1) == 0 else female
	if names.is_empty():
		names = male + female
	var trades: Array = _pool(era, "minor_npc_trades")
	var districts: Array = _pool(era, "minor_npc_districts")
	var dispositions: Array = _pool(era, "minor_npc_dispositions")
	if names.is_empty() or trades.is_empty() or districts.is_empty() or dispositions.is_empty():
		return {}
	var display_name: String = str(names[rng.next_int(0, names.size() - 1)])
	var trade: String = (
		role_hint if not role_hint.is_empty() else str(trades[rng.next_int(0, trades.size() - 1)])
	)
	var district: String = str(districts[rng.next_int(0, districts.size() - 1)])
	var disposition: String = str(dispositions[rng.next_int(0, dispositions.size() - 1)])
	return {
		"id": "actor_minor_%s" % identity.sha256_text().substr(0, 20),
		"display_name": display_name,
		"actor_kind": "minor_citizen",
		"lineage_id": "",
		"lineage_role": trade,
		"role_keys": [trade],
		"metadata":
		{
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
