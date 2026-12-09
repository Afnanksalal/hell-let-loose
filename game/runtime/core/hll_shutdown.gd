class_name HllShutdown
extends Node
## Registered as the autoload "Shutdown". When the game quits it drops every static cache that
## holds a resource (the content registry, rigs, effect sheets, art textures), so the engine
## does not report resources still in use at exit.


func _exit_tree() -> void:
	release_caches()


## Drops the caches of every class that keeps resources in a static variable.
static func release_caches() -> void:
	HllFx.release_all()
	HllRigLibrary.release()
	HllHouseArt.release()
	HllStageArt.release()
	HllItemIcons.release()
	HllEffectsBattle.release()
	HllEffectsCatalogue.release()
	HllItemCatalog.release()
	HllItemTables.release()
	HllEndingCatalogue.release()
	HllContent.release()
