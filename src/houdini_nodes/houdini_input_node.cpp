#include "houdini_nodes/houdini_input_node.h"

#include "houdini_engine.h"
#include "util/geo/input.h"
#include "util/geo/transform.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/task/task_helpers.h"

#include <memory>

using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::make_noop;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{

HoudiniInputNode::HoudiniInputNode() {}

HoudiniInputNode::~HoudiniInputNode() {}

void HoudiniInputNode::reset_node_id()
{
	HoudiniBaseInputNode::reset_node_id();
	last_geo_hash = 0;
	has_cached_mesh_instance_transform = false;
}

uint64_t HoudiniInputNode::compute_mesh_hash(const godot::Ref<godot::Mesh> &mesh, const godot::Array &attributes)
{
	return GodotHAPI::Util::Geo::extract_mesh_input_data(mesh, attributes).hash;
}

godot::Ref<HoudiniTask> HoudiniInputNode::instantiate()
{
	HAPI_NodeId nid = node_id;
	godot::String name = node_name;
	// A reference, not a raw pointer: the task runs on the worker thread and must not
	// find this node destroyed underneath it if the owning script is freed meanwhile.
	godot::Ref<HoudiniInputNode> self = this;

	return submit("Instantiate input node", nid, [self, name, nid](HoudiniSessionManager *mgr) -> godot::Variant {
		self->node_id = GodotHAPI::Util::Node::create_and_cook_input_node(mgr, name, nid);
		mgr->register_node(self.ptr());
		return self->node_id;
	});
}

godot::Ref<HoudiniTask> HoudiniInputNode::set_geo_from_mesh_instance_3d(godot::MeshInstance3D *mesh_instance, const godot::Array &attributes, bool force)
{
	if (mesh_instance == nullptr)
	{
		return make_failed("MeshInstance3D is null", "Set geo from MeshInstance3D");
	}

	// Extract mesh buffers ONCE on the main thread (thread-safe and avoids 3x surface_get_arrays()).
	godot::Ref<godot::Mesh> mesh = mesh_instance->get_mesh();
	godot::Transform3D xform = mesh_instance->get_global_transform();
	HAPI_NodeId nid = node_id;

	auto mesh_data = std::make_shared<GodotHAPI::Util::Geo::MeshInputData>(GodotHAPI::Util::Geo::extract_mesh_input_data(mesh, attributes));
	const bool geo_changed = force || (mesh_data->hash != last_geo_hash);
	const bool xform_changed = force || !has_cached_mesh_instance_transform || !(last_mesh_instance_transform == xform);

	if (!geo_changed && !xform_changed)
	{
		return make_noop("Set geo from MeshInstance3D (cached)", nid);
	}

	last_geo_hash = mesh_data->hash;
	last_mesh_instance_transform = xform;
	has_cached_mesh_instance_transform = true;

	if (!geo_changed && xform_changed)
	{
		// Only transform changed — skip geo upload
		return submit("Set transform from MeshInstance3D", nid, [nid, xform](HoudiniSessionManager *mgr) -> godot::Variant {
			GodotHAPI::Util::Geo::set_object_transform(mgr, nid, xform);
			return 0;
		});
	}

	return submit("Set geo from MeshInstance3D", nid, [nid, mesh_data, xform](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::create_input_from_mesh_data(mgr, *mesh_data, nid);
		GodotHAPI::Util::Geo::set_object_transform(mgr, nid, xform);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniInputNode::set_geo_from_mesh(godot::Ref<godot::Mesh> mesh, const godot::Array &attributes, bool force)
{
	HAPI_NodeId nid = node_id;

	// Extract mesh buffers ONCE on the main thread and hand the CPU-side snapshot to the worker.
	auto mesh_data = std::make_shared<GodotHAPI::Util::Geo::MeshInputData>(GodotHAPI::Util::Geo::extract_mesh_input_data(mesh, attributes));
	if (!force && mesh_data->hash == last_geo_hash)
	{
		return make_noop("Set geo from Mesh (cached)", nid);
	}

	last_geo_hash = mesh_data->hash;

	return submit("Set geo from Mesh", nid, [nid, mesh_data](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::create_input_from_mesh_data(mgr, *mesh_data, nid);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniInputNode::set_geo_from_points(godot::PackedVector3Array positions, godot::Dictionary point_attrs, bool force)
{
	(void)force;
	HAPI_NodeId nid = node_id;
	godot::Ref<HoudiniInputNode> self = this;
	last_geo_hash = 0;

	return submit("Set geo from Points", nid, [self, nid, positions, point_attrs](HoudiniSessionManager *mgr) -> godot::Variant {
		HAPI_NodeId out_id = GodotHAPI::Util::Geo::create_input_from_points(mgr, positions, point_attrs, nid);
		self->node_id = out_id;
		mgr->register_node(self.ptr());
		return out_id;
	});
}

void HoudiniInputNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("set_geo_from_mesh_instance_3d", "mesh_instance_3d", "attributes", "force"),
			&HoudiniInputNode::set_geo_from_mesh_instance_3d, DEFVAL(godot::Array()), DEFVAL(false));
	godot::ClassDB::bind_method(
			godot::D_METHOD("set_geo_from_mesh", "mesh", "attributes", "force"), &HoudiniInputNode::set_geo_from_mesh, DEFVAL(godot::Array()), DEFVAL(false));
	godot::ClassDB::bind_method(godot::D_METHOD("set_geo_from_points", "positions", "point_attrs", "force"), &HoudiniInputNode::set_geo_from_points,
			DEFVAL(godot::Dictionary()), DEFVAL(false));
}

} // namespace GodotHAPI
