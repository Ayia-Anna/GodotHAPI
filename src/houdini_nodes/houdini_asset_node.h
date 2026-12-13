#ifndef GODOT_HAPI_ASSET_NODE_H
#define GODOT_HAPI_ASSET_NODE_H

#include "houdini_nodes/houdini_base_node.h"
#include "houdini_task.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace GodotHAPI
{
class HoudiniAssetNode : public HoudiniTransformableInputReceiverNode
{
	GDCLASS(HoudiniAssetNode, HoudiniTransformableInputReceiverNode)

protected:
	godot::String op_name;
	godot::String hda_file_path;
	int sub_asset_index = 0;
	bool load_from_memory = false;
	godot::String geo_file_path;
	godot::PackedStringArray available_asset_names;

public:
	HoudiniAssetNode();
	~HoudiniAssetNode();

	// Returns a task — all HAPI work happens on the scheduler thread
	godot::Ref<HoudiniTask> instantiate() override;
	godot::Ref<HoudiniTask> load_and_instantiate_hda(
			godot::String file_path, int p_sub_asset_index = 0, bool p_load_from_memory = false, bool allow_overwrite = true);
	godot::Ref<HoudiniTask> load_geo_file(godot::String file_path);
	godot::Ref<HoudiniTask> save_geo_to_file(godot::String file_path);
	godot::Ref<HoudiniTask> reload_hda(bool preserve_preset = true);
	godot::Ref<HoudiniTask> destroy_node();

	godot::Ref<HoudiniTask> cook();
	godot::Ref<HoudiniTask> set_parm(godot::String parm_name, godot::Variant value);
	godot::Ref<HoudiniTask> set_parms_batch(godot::Dictionary parms);
	godot::Ref<HoudiniTask> revert_parm_to_default(godot::String parm_name, int index = -1);
	godot::Ref<HoudiniTask> revert_all_parms_to_default();
	godot::Ref<HoudiniTask> set_ramp_parm(godot::String parm_name, godot::Array stops);
	godot::Ref<HoudiniTask> set_preset(godot::PackedByteArray preset);
	godot::Ref<HoudiniTask> get_preset();
	godot::Ref<HoudiniTask> insert_multiparm_instance(int parm_id, int index);
	godot::Ref<HoudiniTask> remove_multiparm_instance(int parm_id, int index);
	godot::Ref<HoudiniTask> get_parms_dict();
	godot::Ref<HoudiniTask> get_input_names();
	// The cooked output, for reading and splitting it from GDScript in code rather
	// than through a fetch config. Optionally loads attributes up front, so a handler
	// can do its whole job with one await.
	godot::Ref<HoudiniTask> get_point_output(godot::PackedStringArray preload_attribs = godot::PackedStringArray());

	// What the last cook actually produced, so a handler that has nothing to do can
	// be skipped without probing for its attributes. Returns a dictionary with
	// has_mesh, has_points, has_curves, has_volumes, point_attributes and
	// prim_attributes; empty when the output cannot be read.
	godot::Ref<HoudiniTask> get_output_summary();

	// The cooked surfaces, for reading and splitting them from GDScript in code.
	// point_attribs names which of N, Cd, uv, uv2 and tangents to read; P always is.
	// preload_attribs are primitive attributes, loaded while the task runs.
	godot::Ref<HoudiniTask> get_surface_output(
			godot::PackedStringArray point_attribs = godot::PackedStringArray(), godot::PackedStringArray preload_attribs = godot::PackedStringArray());

	godot::Ref<HoudiniTask> fetch_surfaces(godot::Ref<godot::Resource> fetch_surface_config);
	godot::Ref<HoudiniTask> fetch_points(godot::Ref<godot::Resource> fetch_point_config);
	godot::Ref<HoudiniTask> get_heightfield_layers(godot::PackedStringArray read_prim_attribs = godot::PackedStringArray());
	godot::Ref<HoudiniTask> fetch_heightfield_layer_image(int part_id);
	godot::Ref<HoudiniTask> fetch_curves(godot::PackedStringArray read_prim_attribs = godot::PackedStringArray(),
			godot::PackedStringArray read_point_attribs = godot::PackedStringArray());

	// Sync accessors (no HAPI call)
	void set_op_name(godot::String name);
	godot::String get_op_name() const;
	void set_hda_file_path(godot::String path);
	godot::String get_hda_file_path() const;
	void set_sub_asset_index(int index);
	int get_sub_asset_index() const;
	void set_load_from_memory(bool enabled);
	bool get_load_from_memory() const;
	void set_geo_file_path(godot::String path);
	godot::String get_geo_file_path() const;
	godot::PackedStringArray get_available_asset_names() const;

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_ASSET_NODE_H
