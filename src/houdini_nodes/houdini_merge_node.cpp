#include "houdini_nodes/houdini_merge_node.h"

#include "houdini_engine.h"
#include "houdini_merge_node.h"
#include "util/geo/input.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/task/task_helpers.h"

using GodotHAPI::Util::Task::make_noop;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{

HoudiniMergeNode::HoudiniMergeNode() {}

HoudiniMergeNode::~HoudiniMergeNode() {}

void HoudiniMergeNode::reset_node_id()
{
	HoudiniInputReceiverNode::reset_node_id();
	cached_source_ids.clear();
}

godot::Ref<HoudiniTask> HoudiniMergeNode::instantiate()
{
	HAPI_NodeId nid = node_id;
	// A reference, not a raw pointer: the task runs on the worker thread and must not
	// find this node destroyed underneath it if the owning script is freed meanwhile.
	godot::Ref<HoudiniMergeNode> self = this;

	return submit("Instantiate merge node", nid, [self, nid](HoudiniSessionManager *mgr) -> godot::Variant {
		self->node_id = GodotHAPI::Util::Geo::create_merge_sop(mgr, nid);
		mgr->register_node(self.ptr());
		return self->node_id;
	});
}

godot::Ref<HoudiniTask> HoudiniMergeNode::connect_inputs(godot::Array inputs, bool force)
{
	// Extract node IDs on main thread (accessing Godot objects)
	godot::PackedInt32Array source_ids;
	source_ids.resize(inputs.size());
	for (int i = 0; i < inputs.size(); ++i)
	{
		HoudiniBaseNode *input_node = Object::cast_to<HoudiniBaseNode>(inputs[i]);
		if (input_node)
		{
			source_ids[i] = input_node->get_id();
		}
	}

	HAPI_NodeId nid = node_id;

	if (!force && source_ids == cached_source_ids)
	{
		return make_noop("Connect merge inputs (cached)", nid);
	}

	cached_source_ids = source_ids;

	return submit("Connect merge inputs", nid, [nid, source_ids](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::connect_to_merge(mgr, nid, source_ids);
		return 0;
	});
}

void HoudiniMergeNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("connect_inputs", "inputs", "force"), &HoudiniMergeNode::connect_inputs, DEFVAL(false));
}

} // namespace GodotHAPI
