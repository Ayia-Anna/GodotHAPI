@tool
class_name HoudiniParmBridge
extends RefCounted

## Parameter Superpowers (#1):
## - A/B Snapshot capture, restore, and toggle compare on any [HoudiniNode3D]
## - One-click Seed Randomizer (detects all int/float *seed* parameters and batch-randomizes them)
## - Automatic [HoudiniParmDriver] creation for Inspector & [AnimationPlayer] keyframing

const SNAPSHOT_META_KEY := &"godot_parm_snapshots"
const ACTIVE_SLOT_META_KEY := &"godot_parm_active_slot"
const DRIVER_NODE_NAME := "HoudiniParmDriver"


static func capture_snapshot(host: Node, asset: HoudiniAssetNode, slot: String) -> bool:
	if host == null or asset == null or asset.get_id() < 0 or slot.is_empty():
		return false
	var preset = await HoudiniNodeUtil.await_task(host, asset.get_preset())
	if not (preset is PackedByteArray) or (preset as PackedByteArray).is_empty():
		return false
	var snaps: Dictionary = host.get_meta(SNAPSHOT_META_KEY, {})
	snaps[slot] = preset
	host.set_meta(SNAPSHOT_META_KEY, snaps)
	host.set_meta(ACTIVE_SLOT_META_KEY, slot)
	return true


static func has_snapshot(host: Node, slot: String) -> bool:
	if host == null or not host.has_meta(SNAPSHOT_META_KEY):
		return false
	var snaps: Dictionary = host.get_meta(SNAPSHOT_META_KEY, {})
	return snaps.has(slot) and snaps[slot] is PackedByteArray and not (snaps[slot] as PackedByteArray).is_empty()


static func restore_snapshot(host: Node, asset: HoudiniAssetNode, slot: String, recook: bool = true) -> bool:
	if not has_snapshot(host, slot) or asset == null or asset.get_id() < 0:
		return false
	var snaps: Dictionary = host.get_meta(SNAPSHOT_META_KEY, {})
	var preset: PackedByteArray = snaps[slot]
	await HoudiniNodeUtil.await_task(host, asset.set_preset(preset))
	host.set_meta(ACTIVE_SLOT_META_KEY, slot)
	if host is HoudiniNode3D:
		(host as HoudiniNode3D).parm_stash = preset
		if recook:
			await (host as HoudiniNode3D).cook()
	return true


## Toggles between snapshot "A" and "B" (restores whichever is not active).
static func toggle_ab(host: Node, asset: HoudiniAssetNode, recook: bool = true) -> String:
	var active := str(host.get_meta(ACTIVE_SLOT_META_KEY, "A"))
	var target := "B" if active == "A" else "A"
	if not has_snapshot(host, target):
		target = "A" if has_snapshot(host, "A") else ("B" if has_snapshot(host, "B") else "")
	if target.is_empty():
		return ""
	var ok := await restore_snapshot(host, asset, target, recook)
	return target if ok else ""


## Scans a Houdini parameter dictionary and returns all numeric parameters matching "*seed*".
static func find_seed_parms(parms_dict: Dictionary) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	_collect_seed_parms_recursive(parms_dict, found)
	return found


static func _collect_seed_parms_recursive(node_dict: Dictionary, out: Array[Dictionary]) -> void:
	for k in node_dict.keys():
		var entry = node_dict[k]
		if not (entry is Dictionary):
			continue
		var pname := str(entry.get("name", k))
		var label := str(entry.get("label", ""))
		var ptype := int(entry.get("type", -1))
		var low := (pname + " " + label).to_lower()
		if (ptype == HoudiniParmUIBuilder.HoudiniParmType.INT or ptype == HoudiniParmUIBuilder.HoudiniParmType.FLOAT) \
				and (low.contains("seed") or low.contains("rand")):
			out.append(entry)
		for child in entry.get("children", []):
			if child is Dictionary:
				_collect_seed_parms_recursive({str(child.get("name", "")): child}, out)


## Randomizes all seed-like parameters in one batched HAPI call and optionally recooks.
static func randomize_seeds(host: Node, asset: HoudiniAssetNode, recook: bool = true, rng_seed: int = -1) -> Dictionary:
	if host == null or asset == null or asset.get_id() < 0:
		return {}
	var parms = await HoudiniNodeUtil.await_task(host, asset.get_parms_dict())
	if not (parms is Dictionary):
		return {}

	var seed_entries := find_seed_parms(parms)
	if seed_entries.is_empty():
		return {}

	var rng := RandomNumberGenerator.new()
	if rng_seed >= 0:
		rng.seed = rng_seed
	else:
		rng.randomize()

	var batch: Dictionary = {}
	for entry in seed_entries:
		var pname := str(entry.get("name", ""))
		var ptype := int(entry.get("type", HoudiniParmUIBuilder.HoudiniParmType.INT))
		var has_min := bool(entry.get("has_min", false))
		var has_max := bool(entry.get("has_max", false))
		var lo := float(entry.get("min", 0.0)) if has_min else 0.0
		var hi := float(entry.get("max", 99999.0)) if has_max else 99999.0
		if hi <= lo:
			hi = lo + 1000.0
		if ptype == HoudiniParmUIBuilder.HoudiniParmType.INT:
			batch[pname] = rng.randi_range(int(lo), int(hi))
		else:
			batch[pname] = rng.randf_range(lo, hi)

	if not batch.is_empty():
		await HoudiniNodeUtil.await_task(host, asset.set_parms_batch(batch))
		if host is HoudiniNode3D and recook:
			await (host as HoudiniNode3D).cook()
	return batch


## Ensures a [HoudiniParmDriver] child exists under [param host] so its promoted parameters
## can be keyframed in [AnimationPlayer] or edited directly in the Inspector.
static func ensure_parm_driver(host: Node) -> HoudiniParmDriver:
	if host == null:
		return null
	var existing := host.get_node_or_null(DRIVER_NODE_NAME) as HoudiniParmDriver
	if existing != null:
		return existing
	var driver := HoudiniParmDriver.new()
	driver.name = DRIVER_NODE_NAME
	host.add_child(driver)
	HoudiniNodeUtil.set_editor_owner(host, driver)
	return driver


## Builds the compact A/B Snapshot + Seed Randomizer + Promote-to-AnimationPlayer toolbar row.
static func build_quick_toolbar(get_host: Callable, get_asset: Callable, on_changed: Callable = Callable()) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "ParmSuperpowersRow"

	var snap_a := Button.new()
	snap_a.text = "Snap A"
	snap_a.tooltip_text = "Capture current HDA parameters into Snapshot A"
	snap_a.pressed.connect(func() -> void:
		await capture_snapshot(get_host.call(), get_asset.call(), "A")
	)

	var snap_b := Button.new()
	snap_b.text = "Snap B"
	snap_b.tooltip_text = "Capture current HDA parameters into Snapshot B"
	snap_b.pressed.connect(func() -> void:
		await capture_snapshot(get_host.call(), get_asset.call(), "B")
	)

	var toggle_btn := Button.new()
	toggle_btn.text = "A/B"
	toggle_btn.tooltip_text = "Toggle between Snapshot A and Snapshot B"
	toggle_btn.pressed.connect(func() -> void:
		var slot := await toggle_ab(get_host.call(), get_asset.call(), true)
		if not slot.is_empty() and on_changed.is_valid():
			on_changed.call()
	)

	var seed_btn := Button.new()
	seed_btn.text = "Randomize Seeds"
	seed_btn.tooltip_text = "Randomize all *seed* parameters and recook"
	seed_btn.pressed.connect(func() -> void:
		var updated := await randomize_seeds(get_host.call(), get_asset.call(), true)
		if not updated.is_empty() and on_changed.is_valid():
			on_changed.call()
	)

	var anim_btn := Button.new()
	anim_btn.text = "Promote Anim"
	anim_btn.tooltip_text = "Attach HoudiniParmDriver child to keyframe HDA parameters in AnimationPlayer"
	anim_btn.pressed.connect(func() -> void:
		var host: Node = get_host.call()
		var asset: HoudiniAssetNode = get_asset.call()
		if host != null and asset != null and asset.get_id() >= 0:
			var parms = await HoudiniNodeUtil.await_task(host, asset.get_parms_dict())
			if parms is Dictionary:
				var driver := ensure_parm_driver(host)
				driver.promote_from_parms_dict(parms)
	)

	row.add_child(snap_a)
	row.add_child(snap_b)
	row.add_child(toggle_btn)
	row.add_child(seed_btn)
	row.add_child(anim_btn)
	return row
