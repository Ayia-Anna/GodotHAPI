#ifndef GODOT_HAPI_HEIGHTFIELD_INPUT_NODE_H
#define GODOT_HAPI_HEIGHTFIELD_INPUT_NODE_H

#include "houdini_nodes/houdini_base_node.h"
#include "houdini_task.h"

#include <cstdint>

#include <godot_cpp/variant/dictionary.hpp>

namespace GodotHAPI
{
class HoudiniHeightfieldInputNode : public HoudiniBaseInputNode
{
	GDCLASS(HoudiniHeightfieldInputNode, HoudiniBaseInputNode)

private:
	HAPI_NodeId height_node_id;
	HAPI_NodeId mask_node_id;
	HAPI_NodeId merge_node_id;
	int x_size;
	int y_size;
	float voxel_size;
	uint64_t last_layers_hash = 0;

	// Internal instantiate for use within task lambdas (runs on worker thread)
	void instantiate_internal(HoudiniSessionManager *session_mgr);

	static uint64_t compute_layers_hash(const godot::Dictionary &layers, float voxel_size, float height_scale);

public:
	HoudiniHeightfieldInputNode();
	~HoudiniHeightfieldInputNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> instantiate() override;
	godot::Ref<HoudiniTask> set_layers(godot::Dictionary layers, float voxel_size = 1.0f, float height_scale = 1.0f, bool force = false);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_HEIGHTFIELD_INPUT_NODE_H
