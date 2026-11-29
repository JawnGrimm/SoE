class_name CalendarFormatter
extends RefCounted


static func format_period(period_index: int, era_metadata: Dictionary) -> String:
	if period_index < 0:
		return "Period —"
	var periods_per_year: int = maxi(1, ActionValue.to_int(era_metadata.get("periods_per_year", 1)))
	var season_names_value: Variant = era_metadata.get("season_names", [])
	var season_names: Array = season_names_value if season_names_value is Array else []
	var normalized_period: int = maxi(0, period_index)
	var year_number: int = int(normalized_period / periods_per_year) + 1
	var season_index: int = normalized_period % periods_per_year
	var ordinal_period: int = normalized_period + 1
	var season_name: String = (
		str(season_names[season_index])
		if season_index < season_names.size()
		else "Period %d" % (season_index + 1)
	)
	return "Year %d · %s (Period %d)" % [year_number, season_name, ordinal_period]
