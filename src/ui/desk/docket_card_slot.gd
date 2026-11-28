class_name DocketCardSlot
extends CardSlot

@export var accepted_kind: StringName = &""


func _check_conditions(card: Card) -> bool:
	if not card is DocketCard:
		return false
	var data: DocketCardData = card.card_data as DocketCardData
	return data != null and data.kind == accepted_kind
