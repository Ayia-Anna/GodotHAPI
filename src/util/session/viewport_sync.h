#ifndef GODOT_HAPI_VIEWPORT_SYNC_H
#define GODOT_HAPI_VIEWPORT_SYNC_H

#include "houdini_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace GodotHAPI
{

// Dedicated C++ subdomain for P2.10 NodeSync, GeoSync & Viewport Sync:
// - Read/Write Houdini SessionSync viewport camera (HAPI_GetViewport / HAPI_SetViewport)
// - Resolve arbitrary Houdini node paths (/obj/geo1/OUT) <-> HAPI_NodeId
// - Browse live Houdini scene graph nodes (ComposeChildNodeList + batched string lookup)
// - Poll node cook counts for lightweight Live Sync change detection
class HoudiniViewportSync : public godot::RefCounted
{
	GDCLASS(HoudiniViewportSync, godot::RefCounted)

public:
	HoudiniViewportSync() = default;
	~HoudiniViewportSync() override = default;

	godot::Ref<HoudiniTask> get_houdini_viewport();
	godot::Ref<HoudiniTask> set_houdini_viewport(godot::Vector3 pivot_position, godot::Quaternion rotation, float offset = 10.0f);

	godot::Ref<HoudiniTask> resolve_node_path(godot::String node_path, int parent_node_id = -1);
	godot::Ref<HoudiniTask> get_node_path(int node_id, int relative_to_node_id = -1);
	godot::Ref<HoudiniTask> list_scene_nodes(godot::String parent_path = "/obj", bool recursive = true);
	godot::Ref<HoudiniTask> get_node_cook_count(int node_id);
	godot::Ref<HoudiniTask> get_display_geo_node_id(int node_id);
	// Profiles a Houdini network (cook counts, types, and upstream input dependencies) for Sync diagnostics (#4).
	godot::Ref<HoudiniTask> profile_network(godot::String parent_path = "/obj", bool recursive = true);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_VIEWPORT_SYNC_H
