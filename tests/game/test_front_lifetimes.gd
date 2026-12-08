extends GdUnitTestSuite
## The game's fronts and desks are RefCounted. A lambda stored inside one holds the object
## that made it, so a lambda kept by a child it owns is a cycle and nothing frees either:
## at exit the engine reports leaked instances and "resources still in use", which fails
## the smoke test. Each front here must be freed once the last outside reference goes.


func _gone(ref: WeakRef) -> bool:
	return ref.get_ref() == null


func test_the_life_desk_is_freed_when_released() -> void:
	var desk := HllLifeDesk.new(HllGrowthFront.new(), Net, Callable())
	var ref: WeakRef = weakref(desk)
	desk = null
	assert_bool(_gone(ref)).is_true()


func test_a_started_life_front_is_freed_when_released() -> void:
	var life := HllLifeFront.new()
	life.begin(CampaignState.new(), HllCampaignProgress.new(), 1, {})
	var ref: WeakRef = weakref(life)
	life = null
	assert_bool(_gone(ref)).is_true()


func test_an_attached_battle_front_is_freed_with_its_home() -> void:
	var net: HllNet = auto_free(HllNet.new())
	var home := HllHomeFront.new(net)
	var fights := HllBattleFront.new()
	assert_str(fights.attach(net, home)).is_empty()
	var fights_ref: WeakRef = weakref(fights)
	var home_ref: WeakRef = weakref(home)
	fights = null
	home = null
	assert_bool(_gone(fights_ref)).is_true()
	assert_bool(_gone(home_ref)).is_true()
