#ifndef HEGO_MATERIAL_EXTRACTOR_H
#define HEGO_MATERIAL_EXTRACTOR_H

#include "hego_task.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace HEGo
{

// Dedicated C++ subdomain (P1.6) for Houdini material inspection and texture extraction.
// Keeps HEGoAssetNode and HEGoAPI thin per ARCHITECTURE.md.
class HEGoMaterialExtractor : public godot::RefCounted
{
	GDCLASS(HEGoMaterialExtractor, godot::RefCounted)

public:
	HEGoMaterialExtractor() = default;
	~HEGoMaterialExtractor() override = default;

	// Queries HAPI_GetMaterialNodeIdsOnFaces on the display geo of asset_node_id.
	// Returns { ok, are_all_same, material_ids: PackedInt32Array }.
	godot::Ref<HEGoTask> get_face_material_ids(int asset_node_id, int part_id = 0);

	// Reads HAPI_MaterialInfo and full parameter dictionary of material_node_id.
	// Returns { ok, node_id, exists, has_changed, parms: Dictionary }.
	godot::Ref<HEGoTask> extract_material_info(int material_node_id);

	// Renders a texture parameter on material_node_id and extracts it into a Godot Image.
	godot::Ref<HEGoTask> extract_texture_image(int material_node_id, godot::String texture_parm_name, godot::String image_planes = "C A");

	static void _bind_methods();
};

} // namespace HEGo

#endif // HEGO_MATERIAL_EXTRACTOR_H
