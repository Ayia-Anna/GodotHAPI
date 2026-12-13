#ifndef GODOT_HAPI_BASE_NODE_H
#define GODOT_HAPI_BASE_NODE_H

#include "hapi/houdini_api.h"

#include "houdini_nodes/houdini_trackable_node.h"
#include "houdini_session_manager.h"
#include "houdini_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/transform3d.hpp>

namespace GodotHAPI
{
class HoudiniBaseNode : public HoudiniTrackableNode
{
	GDCLASS(HoudiniBaseNode, HoudiniTrackableNode)
protected:
	HAPI_NodeId node_id;

	HoudiniSessionManager *get_session_manager();

public:
	HoudiniBaseNode();
	~HoudiniBaseNode();

	HAPI_NodeId get_id() const;

	// Attaches this handle to an externally-owned Houdini node (e.g. HoudiniNodeSync targeting /obj/geo1/OUT).
	void attach_node_id(int id);

	void reset_node_id() override;

	virtual godot::Ref<HoudiniTask> instantiate();

	static void _bind_methods();
};

/**
 * What one input slot is currently wired to.
 *
 * Both the source node and which of its outputs, because an HDA can have several and
 * caching on the node alone would skip a call that moves an input from one to another.
 */
struct InputConnection
{
	HAPI_NodeId source_node_id = -1;
	int output_index = 0;

	bool operator==(const InputConnection &other) const
	{
		return source_node_id == other.source_node_id && output_index == other.output_index;
	}
};

class HoudiniInputReceiverNode : public HoudiniBaseNode
{
	GDCLASS(HoudiniInputReceiverNode, HoudiniBaseNode)

protected:
	godot::HashMap<int, InputConnection> cached_connections;

public:
	HoudiniInputReceiverNode();
	~HoudiniInputReceiverNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> connect_input(const HoudiniBaseNode *other_node, int input_index, int output_index = 0, bool force = false);

	static void _bind_methods();
};

class HoudiniTransformableNode : public HoudiniBaseNode
{
	GDCLASS(HoudiniTransformableNode, HoudiniBaseNode)

protected:
	godot::Transform3D last_transform;
	bool has_cached_transform = false;

public:
	HoudiniTransformableNode();
	~HoudiniTransformableNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> set_transform(godot::Transform3D xform, bool force = false);

	static void _bind_methods();
};

class HoudiniTransformableNamedNode : public HoudiniTransformableNode
{
	GDCLASS(HoudiniTransformableNamedNode, HoudiniTransformableNode)

protected:
	godot::String node_name;

public:
	HoudiniTransformableNamedNode();
	~HoudiniTransformableNamedNode();

	void set_node_name(godot::String name);
	godot::String get_node_name() const;

	static void _bind_methods();
};

class HoudiniBaseInputNode : public HoudiniTransformableNamedNode
{
	GDCLASS(HoudiniBaseInputNode, HoudiniTransformableNamedNode)

public:
	HoudiniBaseInputNode();
	~HoudiniBaseInputNode();

	void set_prim_attr(godot::String name, godot::Variant value);

	static void _bind_methods();
};

class HoudiniTransformableInputReceiverNode : public HoudiniTransformableNode
{
	GDCLASS(HoudiniTransformableInputReceiverNode, HoudiniTransformableNode)

protected:
	godot::HashMap<int, InputConnection> cached_connections;

public:
	HoudiniTransformableInputReceiverNode();
	~HoudiniTransformableInputReceiverNode();

	void reset_node_id() override;
	godot::Ref<HoudiniTask> connect_input(const HoudiniBaseNode *other_node, int input_index, int output_index = 0, bool force = false);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_BASE_NODE_H
