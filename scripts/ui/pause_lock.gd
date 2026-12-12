extends RefCounted
## Shared pause lock for everything that stops time while it is on screen (clay tablet,
## Book of Decrees, Edubba, Chronicle, system menu, stele).
##
## The first holder remembers whether the clock was paused; while anyone holds the lock the
## clock stays paused; when the last holder lets go the remembered state comes back. Holders
## may release in any order, so a petition arriving over an open book cannot unpause the
## game behind it or leave it paused for ever.

static var _holders: Array[int] = []   ## instance ids, in the order they acquired
static var _restore_paused := true


## `who` starts holding the clock paused. Safe to call twice.
static func acquire(who: Object) -> void:
	_prune()
	var id := who.get_instance_id()
	if _holders.has(id):
		return
	var clock := _clock()
	if _holders.is_empty():
		_restore_paused = clock.paused if clock != null else true
	_holders.append(id)
	if clock != null:
		clock.set_paused(true)


## `who` lets go. `restore` = false leaves the clock paused even after the last holder has
## released (the campaign is over, a new one is about to load).
static func release(who: Object, restore: bool = true) -> void:
	var id := who.get_instance_id()
	if not _holders.has(id):
		return
	_holders.erase(id)
	_prune()
	if not restore:
		_restore_paused = true
	var clock := _clock()
	if _holders.is_empty() and clock != null:
		clock.set_paused(_restore_paused)


## Drops `who` without touching the clock (the holder is leaving the tree: scene reload).
static func forget(who: Object) -> void:
	_holders.erase(who.get_instance_id())


static func is_held() -> bool:
	_prune()
	return not _holders.is_empty()


static func holds(who: Object) -> bool:
	return _holders.has(who.get_instance_id())


## Forgets every holder (a new campaign replaced the clock state).
static func reset() -> void:
	_holders.clear()
	_restore_paused = true


## The SimClock autoload, looked up by path so this script also compiles where autoload
## names are unknown (headless `--script` test runs).
static func _clock() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"SimClock") if tree != null else null


## Holders that were freed without releasing (scene reloads) no longer count.
static func _prune() -> void:
	for i in range(_holders.size() - 1, -1, -1):
		if not is_instance_id_valid(_holders[i]):
			_holders.remove_at(i)
