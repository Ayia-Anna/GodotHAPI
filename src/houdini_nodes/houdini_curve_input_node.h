#ifndef GODOT_HAPI_CURVE_INPUT_NODE_H
#define GODOT_HAPI_CURVE_INPUT_NODE_H

#include "houdini_nodes/houdini_base_node.h"
#include "houdini_task.h"

#include <cstdint>

#include <godot_cpp/classes/path3d.hpp>
#include <godot_cpp/variant/transform3d.hpp>

namespace GodotHAPI
{
class HoudiniCurveInputNode : public HoudiniBaseInputNode
{
	GDCLASS(HoudiniCurveInputNode, HoudiniBaseInputNode)

private:
	godot::String node_name;
	uint64_t last_curve_hash = 0;

public:
	HoudiniCurveInputNode();
	~HoudiniCurveInputNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> instantiate() override;
	godot::Ref<HoudiniTask> set_curve_from_path_3d(godot::Path3D *path3d, float target_length, bool force = false);
	godot::Ref<HoudiniTask> set_bezier_curve_from_path_3d(godot::Path3D *path3d, bool force = false);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_CURVE_INPUT_NODE_H
