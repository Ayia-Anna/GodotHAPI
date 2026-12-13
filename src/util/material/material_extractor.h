#ifndef GODOT_HAPI_MATERIAL_EXTRACTOR_H
#define GODOT_HAPI_MATERIAL_EXTRACTOR_H

#include "houdini_task.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace GodotHAPI
{

// Dedicated C++ subdomain (P1.6) for Houdini material inspection and texture extraction.
// Keeps HoudiniAssetNode and HoudiniEngine thin per ARCHITECTURE.md.
class HoudiniMaterialExtractor : public godot::RefCounted
{
	GDCLASS(HoudiniMaterialExtractor, godot::RefCounted)

public:
	HoudiniMaterialExtractor() = default;
	~HoudiniMaterialExtractor() override = default;

	// Queries HAPI_GetMaterialNodeIdsOnFaces on the display geo of asset_node_id.
	// Returns { ok, are_all_same, material_ids: PackedInt32Array }.
	godot::Ref<HoudiniTask> get_face_material_ids(int asset_node_id, int part_id = 0);

	// Reads HAPI_MaterialInfo and full parameter dictionary of material_node_id.
	// Returns { ok, node_id, exists, has_changed, parms: Dictionary }.
	godot::Ref<HoudiniTask> extract_material_info(int material_node_id);

	// Renders a texture parameter on material_node_id and extracts it into a Godot Image.
	godot::Ref<HoudiniTask> extract_texture_image(int material_node_id, godot::String texture_parm_name, godot::String image_planes = "C A");

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_MATERIAL_EXTRACTOR_H
