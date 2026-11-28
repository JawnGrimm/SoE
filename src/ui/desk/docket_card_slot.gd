class_name DocketCardSlot
extends CardSlot

@export var accepted_kind: StringName = &""


func _check_conditions(card: Card) -> bool:
	if not card is DocketCard:
		return false
	var docket_card: DocketCard = card
	var data_value: Variant = docket_card.card_data
	if not data_value is DocketCardData:
		return false
	var data: DocketCardData = data_value
	return data.kind == accepted_kind
