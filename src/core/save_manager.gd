class_name SaveManager
extends RefCounted

const SAVE_DIRECTORY: String = "user://saves"
const PENDING_SAVE_PATH: String = "user://saves/.new_career.sqlite"

var _database: CampaignDB
var _active_path: String = ""
var _uses_memory_database: bool = false
var _uses_external_database_path: bool = false


func prepare_new_campaign(database_path_override: String = "") -> CampaignDB:
	if not close_database():
		return null
	_uses_memory_database = database_path_override == ":memory:"
	_uses_external_database_path = (
		not database_path_override.is_empty() and not _uses_memory_database
	)
	if _uses_memory_database:
		_active_path = ":memory:"
	elif _uses_external_database_path:
		_active_path = database_path_override
	else:
		if not _ensure_save_directory():
			return null
		_active_path = PENDING_SAVE_PATH
		_remove_database_files(_active_path)
	_database = CampaignDB.new()
	if not _database.open_database(_active_path):
		_database = null
		_active_path = ""
		return null
	return _database


func finalize_new_campaign(campaign_id: String) -> bool:
	if _database == null or not _database.is_open() or campaign_id.is_empty():
		return false
	if _uses_memory_database or _uses_external_database_path:
		return true
	return _finalize_campaign_file(campaign_id)


func _finalize_campaign_file(campaign_id: String) -> bool:
	var final_path: String = _save_path_for_campaign(campaign_id)
	if final_path.is_empty() or FileAccess.file_exists(final_path):
		return false
	if not _database.close_database():
		return false
	_database = null
	var rename_error: Error = DirAccess.rename_absolute(
		ProjectSettings.globalize_path(_active_path), ProjectSettings.globalize_path(final_path)
	)
	if rename_error != OK:
		return false
	_active_path = final_path
	_database = CampaignDB.new()
	if not _database.open_database(_active_path):
		_database = null
		_active_path = ""
		return false
	var metadata: Dictionary = _database.get_save_metadata()
	return str(metadata.get("campaign_id", "")) == campaign_id


func load_campaign(campaign_id: String) -> CampaignDB:
	var save_path: String = _save_path_for_campaign(campaign_id)
	if save_path.is_empty() or not FileAccess.file_exists(save_path):
		return null
	if not close_database():
		return null
	_database = CampaignDB.new()
	if not _database.open_database(save_path):
		_database = null
		return null
	var metadata: Dictionary = _database.get_save_metadata()
	if str(metadata.get("campaign_id", "")) != campaign_id:
		_database.close_database()
		_database = null
		return null
	_active_path = save_path
	_uses_memory_database = false
	_uses_external_database_path = false
	return _database


func continue_campaign() -> Dictionary:
	var saves: Array[Dictionary] = list_saves()
	if saves.is_empty():
		return {}
	var campaign_id: String = str(saves[0].get("campaign_id", ""))
	var database: CampaignDB = load_campaign(campaign_id)
	if database == null:
		return {}
	var result: Dictionary = database.get_save_metadata()
	result["database"] = database
	return result


func list_saves() -> Array[Dictionary]:
	if not _ensure_save_directory():
		return []
	var save_files: PackedStringArray = DirAccess.get_files_at(SAVE_DIRECTORY)
	var saves: Array[Dictionary] = []
	for file_name: String in save_files:
		if not file_name.ends_with(".sqlite") or file_name.begins_with("."):
			continue
		var save_path: String = SAVE_DIRECTORY.path_join(file_name)
		var temporary_database: CampaignDB = CampaignDB.new()
		if not temporary_database.open_database(save_path):
			continue
		var metadata: Dictionary = temporary_database.get_save_metadata()
		temporary_database.close_database()
		if metadata.is_empty():
			continue
		metadata["modified_time"] = FileAccess.get_modified_time(save_path)
		saves.append(metadata)
	saves.sort_custom(
		func(left: Dictionary, right: Dictionary) -> bool:
			var left_modified: int = int(str(left.get("modified_time", 0)))
			var right_modified: int = int(str(right.get("modified_time", 0)))
			if left_modified != right_modified:
				return left_modified > right_modified
			var left_created: int = str(left.get("created_at", "0")).to_int()
			var right_created: int = str(right.get("created_at", "0")).to_int()
			return left_created > right_created
	)
	return saves


func delete_save(campaign_id: String) -> bool:
	var save_path: String = _save_path_for_campaign(campaign_id)
	if save_path.is_empty() or not FileAccess.file_exists(save_path):
		return false
	if _active_path == save_path and not close_database():
		return false
	return _remove_database_files(save_path)


func get_active_database() -> CampaignDB:
	return _database


func get_active_path() -> String:
	return _active_path


func close_database() -> bool:
	if _database == null:
		return true
	var closed: bool = _database.close_database()
	if closed:
		_database = null
		_active_path = ""
		_uses_memory_database = false
		_uses_external_database_path = false
	return closed


func _save_path_for_campaign(campaign_id: String) -> String:
	var safe_id: String = campaign_id.strip_edges()
	if safe_id.is_empty():
		return ""
	for character: String in safe_id:
		if not (
			(character >= "a" and character <= "z")
			or (character >= "A" and character <= "Z")
			or (character >= "0" and character <= "9")
			or character == "-"
			or character == "_"
		):
			return ""
	return SAVE_DIRECTORY.path_join("%s.sqlite" % safe_id)


func _ensure_save_directory() -> bool:
	var absolute_directory: String = ProjectSettings.globalize_path(SAVE_DIRECTORY)
	return DirAccess.make_dir_recursive_absolute(absolute_directory) == OK


func _remove_database_files(database_path: String) -> bool:
	var absolute_path: String = ProjectSettings.globalize_path(database_path)
	var succeeded: bool = true
	for path: String in [absolute_path, absolute_path + "-wal", absolute_path + "-shm"]:
		if FileAccess.file_exists(path):
			if DirAccess.remove_absolute(path) != OK:
				succeeded = false
	return succeeded
