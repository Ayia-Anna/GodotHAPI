#include "houdini_task.h"

#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include "util/log/log.h"

namespace GodotHAPI
{
HoudiniTask::HoudiniTask() {}

HoudiniTask::~HoudiniTask() {}

godot::Variant HoudiniTask::execute(HoudiniSessionManager *mgr)
{
	if (!work_fn)
	{
		return godot::Variant();
	}

	const godot::Variant value = work_fn(mgr);

	// Release the captures now the work is done. A completed task stays in the
	// scheduler's history so the bottom panel can list it, and keeping its lambda alive
	// there pins everything the lambda captured: the node reference, mesh data, whole
	// heightfield images. Only the status, result and description are wanted afterwards.
	work_fn = nullptr;

	return value;
}

int HoudiniTask::get_status() const { return status.load(std::memory_order_acquire); }

bool HoudiniTask::is_cancelled() const { return status.load(std::memory_order_acquire) == CANCELLED; }

godot::Variant HoudiniTask::get_result() const { return result; }

godot::String HoudiniTask::get_error_message() const { return error_message; }

godot::String HoudiniTask::get_description() const { return description; }

int HoudiniTask::get_node_id() const { return static_cast<int>(node_id); }

void HoudiniTask::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("get_status"), &HoudiniTask::get_status);
	godot::ClassDB::bind_method(godot::D_METHOD("is_cancelled"), &HoudiniTask::is_cancelled);
	godot::ClassDB::bind_method(godot::D_METHOD("get_result"), &HoudiniTask::get_result);
	godot::ClassDB::bind_method(godot::D_METHOD("get_error_message"), &HoudiniTask::get_error_message);
	godot::ClassDB::bind_method(godot::D_METHOD("get_description"), &HoudiniTask::get_description);
	godot::ClassDB::bind_method(godot::D_METHOD("get_node_id"), &HoudiniTask::get_node_id);

	BIND_ENUM_CONSTANT(PENDING);
	BIND_ENUM_CONSTANT(RUNNING);
	BIND_ENUM_CONSTANT(COMPLETED);
	BIND_ENUM_CONSTANT(FAILED);
	BIND_ENUM_CONSTANT(CANCELLED);
}

} // namespace GodotHAPI
