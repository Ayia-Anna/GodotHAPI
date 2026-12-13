#ifndef GODOT_HAPI_MERGE_NODE_H
#define GODOT_HAPI_MERGE_NODE_H

#include "houdini_nodes/houdini_base_node.h"
#include "houdini_task.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/transform3d.hpp>

namespace GodotHAPI
{
class HoudiniMergeNode : public HoudiniInputReceiverNode
{
	GDCLASS(HoudiniMergeNode, HoudiniInputReceiverNode)

private:
	godot::PackedInt32Array cached_source_ids;

public:
	HoudiniMergeNode();
	~HoudiniMergeNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> instantiate() override;
	godot::Ref<HoudiniTask> connect_inputs(godot::Array inputs, bool force = false);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_MERGE_NODE_H
