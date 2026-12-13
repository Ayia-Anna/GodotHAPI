#ifndef HEGO_FETCH_INSTANCERS_H
#define HEGO_FETCH_INSTANCERS_H

#include "hego_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace HEGo
{

// Dedicated C++ subdomain (P1.8) for extracting Houdini Part Instancers / Packed Primitives
// using HAPI_GetInstancedPartIds and HAPI_GetInstancerPartTransforms.
class HEGoInstancerExtractor : public godot::RefCounted
{
	GDCLASS(HEGoInstancerExtractor, godot::RefCounted)

public:
	HEGoInstancerExtractor() = default;
	~HEGoInstancerExtractor() override = default;

	// Configures HAPI_CookOptions.packedPrimInstancingMode (true = HIERARCHY, false = FLAT).
	void set_hierarchy_instancing(bool enabled);
	bool is_hierarchy_instancing() const;

	// Extracts all HAPI_PARTTYPE_INSTANCER parts from asset_node_id's display geometry.
	// Returns Array of Dictionaries:
	//   { part_id, instanced_surfaces: Array[HEGoSurfaceOutput], transforms: Array[Transform3D],
	//     colors: PackedColorArray, custom_data: PackedColorArray }
	godot::Ref<HEGoTask> extract_part_instancers(
			int asset_node_id, godot::PackedStringArray point_attribs = godot::PackedStringArray());

	static void _bind_methods();
};

} // namespace HEGo

#endif // HEGO_FETCH_INSTANCERS_H
