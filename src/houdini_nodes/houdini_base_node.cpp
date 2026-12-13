#include "houdini_nodes/houdini_base_node.h"

#include "houdini_engine.h"
#include "houdini_base_node.h"
#include "util/geo/input.h"
#include "util/geo/transform.h"
#include "util/task/task_helpers.h"

using GodotHAPI::Util::Task::make_noop;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{

HoudiniBaseNode::HoudiniBaseNode() : node_id(-1) {}

HoudiniBaseNode::~HoudiniBaseNode() {}

HAPI_NodeId HoudiniBaseNode::get_id() const { return node_id; }

void HoudiniBaseNode::attach_node_id(int id)
{
	node_id = static_cast<HAPI_NodeId>(id);
	if (node_id >= 0)
	{
		HoudiniSessionManager *mgr = get_session_manager();
		if (mgr != nullptr)
		{
			mgr->register_node(this);
		}
	}
}

void HoudiniBaseNode::reset_node_id() { node_id = -1; }

HoudiniSessionManager *HoudiniBaseNode::get_session_manager() { return GodotHAPI::HoudiniEngine::get_singleton()->get_session_manager(); }

godot::Ref<HoudiniTask> HoudiniBaseNode::instantiate()
{
	// Virtual method — default returns a no-op completed task
	godot::Ref<HoudiniTask> task;
	task.instantiate();
	task->description = "Instantiate (base)";
	task->status.store(HoudiniTask::COMPLETED, std::memory_order_release);
	return task;
}

void HoudiniBaseNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("get_id"), &HoudiniBaseNode::get_id);
	godot::ClassDB::bind_method(godot::D_METHOD("attach_node_id", "id"), &HoudiniBaseNode::attach_node_id);
	godot::ClassDB::bind_method(godot::D_METHOD("reset_node_id"), &HoudiniBaseNode::reset_node_id);
	godot::ClassDB::bind_method(godot::D_METHOD("instantiate"), &HoudiniBaseNode::instantiate);
}

// HoudiniInputReceiverNode
HoudiniInputReceiverNode::HoudiniInputReceiverNode() {}

HoudiniInputReceiverNode::~HoudiniInputReceiverNode() {}

void HoudiniInputReceiverNode::reset_node_id()
{
	HoudiniBaseNode::reset_node_id();
	cached_connections.clear();
}

godot::Ref<HoudiniTask> HoudiniInputReceiverNode::connect_input(const HoudiniBaseNode *other_node, int input_index, int output_index, bool force)
{
	HAPI_NodeId target_nid = node_id;
	const InputConnection wanted{ other_node->get_id(), output_index };

	if (!force && cached_connections.has(input_index) && cached_connections[input_index] == wanted)
	{
		return make_noop("Connect input (cached)", target_nid);
	}

	cached_connections[input_index] = wanted;

	return submit("Connect input", target_nid, [target_nid, input_index, wanted](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::connect_node_input(mgr, target_nid, input_index, wanted.source_node_id, wanted.output_index);
		return 0;
	});
}

void HoudiniInputReceiverNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("connect_input", "other_node", "input_index", "output_index", "force"), &HoudiniInputReceiverNode::connect_input,
			DEFVAL(0), DEFVAL(false));
}

// HoudiniTransformableNode
HoudiniTransformableNode::HoudiniTransformableNode() {}

HoudiniTransformableNode::~HoudiniTransformableNode() {}

void HoudiniTransformableNode::reset_node_id()
{
	HoudiniBaseNode::reset_node_id();
	has_cached_transform = false;
}

godot::Ref<HoudiniTask> HoudiniTransformableNode::set_transform(godot::Transform3D xform, bool force)
{
	HAPI_NodeId nid = node_id;

	if (!force && has_cached_transform && last_transform == xform)
	{
		return make_noop("Set transform (cached)", nid);
	}

	last_transform = xform;
	has_cached_transform = true;

	return submit("Set transform", nid, [nid, xform](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::set_object_transform(mgr, nid, xform);
		return 0;
	});
}

void HoudiniTransformableNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("set_transform", "xform", "force"), &HoudiniTransformableNode::set_transform, DEFVAL(false));
}

// HoudiniTransformableInputReceiverNode
HoudiniTransformableInputReceiverNode::HoudiniTransformableInputReceiverNode() {}

HoudiniTransformableInputReceiverNode::~HoudiniTransformableInputReceiverNode() {}

void HoudiniTransformableInputReceiverNode::reset_node_id()
{
	HoudiniTransformableNode::reset_node_id();
	cached_connections.clear();
}

godot::Ref<HoudiniTask> HoudiniTransformableInputReceiverNode::connect_input(const HoudiniBaseNode *other_node, int input_index, int output_index, bool force)
{
	HAPI_NodeId target_nid = node_id;
	const InputConnection wanted{ other_node->get_id(), output_index };

	if (!force && cached_connections.has(input_index) && cached_connections[input_index] == wanted)
	{
		return make_noop("Connect input (cached)", target_nid);
	}

	cached_connections[input_index] = wanted;

	return submit("Connect input", target_nid, [target_nid, input_index, wanted](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::connect_node_input(mgr, target_nid, input_index, wanted.source_node_id, wanted.output_index);
		return 0;
	});
}

void HoudiniTransformableInputReceiverNode::_bind_methods()
{
	godot::ClassDB::bind_method(
			godot::D_METHOD("connect_input", "other_node", "input_index", "output_index", "force"), &HoudiniTransformableInputReceiverNode::connect_input, DEFVAL(0),
			DEFVAL(false));
}

// HoudiniTransformableNamedNode
HoudiniTransformableNamedNode::HoudiniTransformableNamedNode() {}

HoudiniTransformableNamedNode::~HoudiniTransformableNamedNode() {}

void HoudiniTransformableNamedNode::set_node_name(godot::String name) { node_name = name; }

godot::String HoudiniTransformableNamedNode::get_node_name() const { return node_name; }

void HoudiniTransformableNamedNode::_bind_methods() {}

// HoudiniBaseInputNode
HoudiniBaseInputNode::HoudiniBaseInputNode() {}

HoudiniBaseInputNode::~HoudiniBaseInputNode() {}

void HoudiniBaseInputNode::set_prim_attr(godot::String name, godot::Variant value) {}

void HoudiniBaseInputNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("set_prim_attr", "name", "value"), &HoudiniBaseInputNode::set_prim_attr);
}

} // namespace GodotHAPI
