#ifndef HEGO_HANDLE_QUERY_H
#define HEGO_HANDLE_QUERY_H

#include "hego_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>

namespace HEGo
{

// Dedicated C++ subdomain (P1.9) for querying Houdini 3D Handles (Transform / Bound)
// via HAPI_GetHandleInfo & HAPI_GetHandleBindingInfo and committing dragged handle updates.
class HEGoHandleQuery : public godot::RefCounted
{
	GDCLASS(HEGoHandleQuery, godot::RefCounted)

public:
	HEGoHandleQuery() = default;
	~HEGoHandleQuery() override = default;

	// Queries all 3D handles exposed by asset_node_id in a single batched task.
	// Returns Array of { name, type_name, bindings: { handle_parm: { asset_parm, parm_id, parm_index, value } } }.
	godot::Ref<HEGoTask> get_handles(int asset_node_id);

	// Writes an Array of { parm_name: String, index: int, value: float } updates atomically.
	godot::Ref<HEGoTask> apply_handle_bindings(int asset_node_id, godot::Array updates);

	static void _bind_methods();
};

} // namespace HEGo

#endif // HEGO_HANDLE_QUERY_H
