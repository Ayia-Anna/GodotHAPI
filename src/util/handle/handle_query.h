#ifndef GODOT_HAPI_HANDLE_QUERY_H
#define GODOT_HAPI_HANDLE_QUERY_H

#include "houdini_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>

namespace GodotHAPI
{

// Dedicated C++ subdomain (P1.9) for querying Houdini 3D Handles (Transform / Bound)
// via HAPI_GetHandleInfo & HAPI_GetHandleBindingInfo and committing dragged handle updates.
class HoudiniHandleQuery : public godot::RefCounted
{
	GDCLASS(HoudiniHandleQuery, godot::RefCounted)

public:
	HoudiniHandleQuery() = default;
	~HoudiniHandleQuery() override = default;

	// Queries all 3D handles exposed by asset_node_id in a single batched task.
	// Returns Array of { name, type_name, bindings: { handle_parm: { asset_parm, parm_id, parm_index, value } } }.
	godot::Ref<HoudiniTask> get_handles(int asset_node_id);

	// Writes an Array of { parm_name: String, index: int, value: float } updates atomically.
	godot::Ref<HoudiniTask> apply_handle_bindings(int asset_node_id, godot::Array updates);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_HANDLE_QUERY_H
