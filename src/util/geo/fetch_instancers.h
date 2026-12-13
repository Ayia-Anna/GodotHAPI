#ifndef GODOT_HAPI_FETCH_INSTANCERS_H
#define GODOT_HAPI_FETCH_INSTANCERS_H

#include "houdini_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace GodotHAPI
{

// Dedicated C++ subdomain (P1.8) for extracting Houdini Part Instancers / Packed Primitives
// using HAPI_GetInstancedPartIds and HAPI_GetInstancerPartTransforms.
class HoudiniInstancerExtractor : public godot::RefCounted
{
	GDCLASS(HoudiniInstancerExtractor, godot::RefCounted)

public:
	HoudiniInstancerExtractor() = default;
	~HoudiniInstancerExtractor() override = default;

	// Configures HAPI_CookOptions.packedPrimInstancingMode (true = HIERARCHY, false = FLAT).
	void set_hierarchy_instancing(bool enabled);
	bool is_hierarchy_instancing() const;

	// Extracts all HAPI_PARTTYPE_INSTANCER parts from asset_node_id's display geometry.
	// Returns Array of Dictionaries:
	//   { part_id, instanced_surfaces: Array[HoudiniSurfaceOutput], transforms: Array[Transform3D],
	//     colors: PackedColorArray, custom_data: PackedColorArray }
	godot::Ref<HoudiniTask> extract_part_instancers(
			int asset_node_id, godot::PackedStringArray point_attribs = godot::PackedStringArray());

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_FETCH_INSTANCERS_H
