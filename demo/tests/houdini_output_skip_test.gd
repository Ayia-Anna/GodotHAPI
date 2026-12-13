## Covers which output handlers run for a given cook result.
##
## HoudiniNode3D asks HoudiniAssetNode.get_output_summary() once and lets each handler
## decide whether it has anything to do. The rule that matters is the conservative
## one: anything unknown means the handler runs, so a summary that could not be read
## costs time rather than output.
extends SceneTree

var failures := 0


## A cook that produced nothing at all. Not a const: PackedStringArray() is not a
## constant expression.
func no_output() -> Dictionary:
	return {
		"has_mesh": false, "has_points": false, "has_curves": false, "has_volumes": false,
		"point_attributes": PackedStringArray(), "prim_attributes": PackedStringArray(),
	}


func check(condition: bool, what: String) -> void:
	if condition:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		failures += 1


func summary_with(overrides: Dictionary) -> Dictionary:
	var summary := no_output()
	for key in overrides:
		summary[key] = overrides[key]
	return summary


func _initialize() -> void:
	var terrain3d := ClassDB.class_exists("Terrain3D")

	# --- an unreadable summary must never cost output ----------------------
	var unknown := {}
	check(HoudiniMeshOutput.should_handle(unknown), "empty summary still runs mesh output")
	check(HoudiniMultiMeshOutput.should_handle(unknown), "empty summary still runs multimesh output")
	check(HoudiniObjectOutput.should_handle(unknown), "empty summary still runs object spawning")
	check(HoudiniCurveOutput.should_handle(unknown), "empty summary still runs curve output")
	if terrain3d:
		check(HoudiniTerrain3DOutput.should_handle(unknown), "empty summary still runs Terrain3D output")
		check(HoudiniTerrain3DInstancer.should_handle(unknown), "empty summary still runs the Terrain3D instancer")

	# A summary missing a key it needs is unknown for that key alone.
	check(HoudiniMeshOutput.should_handle({"has_points": true}), "a summary without has_mesh still runs mesh output")
	check(HoudiniObjectOutput.should_handle({"has_points": true}),
		"points with an unknown attribute list still run object spawning")

	# --- a cook that produced nothing --------------------------------------
	check(not HoudiniMeshOutput.should_handle(no_output()), "no mesh part, no mesh output")
	check(not HoudiniMultiMeshOutput.should_handle(no_output()), "no points, no multimesh output")
	check(not HoudiniObjectOutput.should_handle(no_output()), "no points, no object spawning")
	check(not HoudiniCurveOutput.should_handle(no_output()), "no curve parts, no curve output")
	if terrain3d:
		check(not HoudiniTerrain3DOutput.should_handle(no_output()), "no volume parts, no Terrain3D output")
		check(not HoudiniTerrain3DInstancer.should_handle(no_output()), "no points, no Terrain3D instancing")

	# --- geometry present, flags absent ------------------------------------
	var bare_points := summary_with({"has_points": true, "point_attributes": PackedStringArray(["P", "N"])})
	check(not HoudiniObjectOutput.should_handle(bare_points), "points without godot_spawn do not spawn objects")
	check(not HoudiniMultiMeshOutput.should_handle(bare_points), "points without houdini_use_multimesh do not instance")

	# --- the flags that switch a handler on --------------------------------
	check(HoudiniObjectOutput.should_handle(summary_with({
		"has_points": true, "point_attributes": PackedStringArray(["P", "godot_spawn"])})),
		"godot_spawn turns object spawning on")
	check(HoudiniMultiMeshOutput.should_handle(summary_with({
		"has_points": true, "point_attributes": PackedStringArray(["P", "houdini_use_multimesh"])})),
		"houdini_use_multimesh turns multimesh output on")
	check(HoudiniMeshOutput.should_handle(summary_with({"has_mesh": true})), "a mesh part turns mesh output on")
	check(HoudiniCurveOutput.should_handle(summary_with({"has_curves": true})), "a curve part turns curve output on")
	if terrain3d:
		check(HoudiniTerrain3DOutput.should_handle(summary_with({"has_volumes": true})),
			"a volume part turns Terrain3D output on")
		check(HoudiniTerrain3DInstancer.should_handle(summary_with({
			"has_points": true, "point_attributes": PackedStringArray(["P", "godot_t3d_use_terrain3d_instancer"])})),
			"godot_t3d_use_terrain3d_instancer turns Terrain3D instancing on")
	else:
		print("  note: Terrain3D is not installed, its handlers were not exercised")

	# --- one output does not drag the others along -------------------------
	var only_mesh := summary_with({"has_mesh": true})
	check(not HoudiniObjectOutput.should_handle(only_mesh), "a mesh-only cook skips object spawning")
	check(not HoudiniCurveOutput.should_handle(only_mesh), "a mesh-only cook skips curve output")

	print("")
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)
