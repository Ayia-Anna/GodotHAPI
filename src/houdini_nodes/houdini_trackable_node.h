#ifndef GODOT_HAPI_TRACKABLE_NODE_H
#define GODOT_HAPI_TRACKABLE_NODE_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/godot.hpp>

namespace GodotHAPI
{
class HoudiniTrackableNode : public godot::RefCounted
{
	GDCLASS(HoudiniTrackableNode, godot::RefCounted)

public:
	/// Removes this node from the session manager's registry. See the definition.
	virtual ~HoudiniTrackableNode();
	virtual void reset_node_id() = 0;

	static void _bind_methods();
};
} // namespace GodotHAPI

#endif // GODOT_HAPI_TRACKABLE_NODE_H