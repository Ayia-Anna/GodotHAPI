#ifndef GODOT_HAPI_INPUT_NODE_H
#define GODOT_HAPI_INPUT_NODE_H

#include "houdini_nodes/houdini_base_node.h"
#include "houdini_task.h"

#include <cstdint>

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/variant/transform3d.hpp>

namespace GodotHAPI
{
class HoudiniInputNode : public HoudiniBaseInputNode
{
	GDCLASS(HoudiniInputNode, HoudiniBaseInputNode)

private:
	godot::String node_name;
	uint64_t last_geo_hash = 0;
	godot::Transform3D last_mesh_instance_transform;
	bool has_cached_mesh_instance_transform = false;

	static uint64_t compute_mesh_hash(const godot::Ref<godot::Mesh> &mesh, const godot::Array &attributes);

public:
	HoudiniInputNode();
	~HoudiniInputNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> instantiate() override;
	godot::Ref<HoudiniTask> set_geo_from_mesh_instance_3d(godot::MeshInstance3D *mesh_instance, const godot::Array &attributes = godot::Array(), bool force = false);
	godot::Ref<HoudiniTask> set_geo_from_mesh(godot::Ref<godot::Mesh> mesh, const godot::Array &attributes = godot::Array(), bool force = false);
	godot::Ref<HoudiniTask> set_geo_from_points(
			godot::PackedVector3Array positions, godot::Dictionary point_attrs = godot::Dictionary(), bool force = false);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_INPUT_NODE_H
