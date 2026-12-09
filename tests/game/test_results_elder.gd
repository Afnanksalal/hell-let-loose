extends GdUnitTestSuite
## The morning card shows the elder who spoke that morning as a rig beside the card.


func _summary() -> Dictionary:
	return {
		"day": 3,
		"night": "won",
		"facts": [],
		"rows": [],
		"memory": [],
	}


func test_an_elder_line_brings_its_elder_onto_the_card() -> void:
	var card: HllResultsCard = auto_free(HllResultsCard.new())
	add_child(card)
	var summary := _summary()
	summary["elder"] = {"rig": "elder_stern", "line": "Now then, bed at eight."}
	card.show_summary(summary, "")
	assert_object(card.elder_actor).is_not_null()
	assert_str(String(card.elder_actor.char_id)).is_equal("elder_stern")
	assert_object(card.elder_actor.lip_sync).is_not_null()
	assert_bool(card.elder_actor.lip_sync.listens_to(&"elder_gramps")).is_true()


func test_a_morning_without_an_elder_shows_none() -> void:
	var card: HllResultsCard = auto_free(HllResultsCard.new())
	add_child(card)
	card.show_summary(_summary(), "")
	assert_object(card.elder_actor).is_null()
