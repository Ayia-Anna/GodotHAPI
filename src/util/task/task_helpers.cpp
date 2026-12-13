#include "util/task/task_helpers.h"

#include "houdini_engine.h"

namespace GodotHAPI::Util::Task
{

godot::Ref<GodotHAPI::HoudiniTask> make_failed(const godot::String &msg, const godot::String &desc, HAPI_NodeId nid)
{
	godot::Ref<HoudiniTask> task;
	task.instantiate();
	task->description = desc;
	task->node_id = nid;
	task->error_message = msg;
	task->status.store(HoudiniTask::FAILED, std::memory_order_release);
	return task;
}

godot::Ref<GodotHAPI::HoudiniTask> submit(const godot::String &desc, HAPI_NodeId nid,
								   std::function<godot::Variant(HoudiniSessionManager *)> fn)
{
	godot::Ref<HoudiniTask> task;
	task.instantiate();
	task->description = desc;
	task->node_id = nid;
	task->work_fn = std::move(fn);
	return HoudiniEngine::get_singleton()->submit_task(task);
}

godot::Ref<GodotHAPI::HoudiniTask> submit_failable(const godot::String &desc, HAPI_NodeId nid,
								   std::function<godot::Variant(HoudiniSessionManager *, GodotHAPI::HoudiniTask *)> fn)
{
	godot::Ref<HoudiniTask> task;
	task.instantiate();
	task->description = desc;
	task->node_id = nid;

	// A raw pointer rather than a Ref, because the lambda this captures into lives on the
	// task itself: a Ref would make the task hold itself alive forever. The scheduler owns a
	// Ref for as long as the work runs, which is the only time the pointer is used.
	HoudiniTask *raw_task = task.ptr();
	task->work_fn = [raw_task, work = std::move(fn)](HoudiniSessionManager *mgr) -> godot::Variant {
		return work(mgr, raw_task);
	};

	return HoudiniEngine::get_singleton()->submit_task(task);
}

void fail(GodotHAPI::HoudiniTask *task, const godot::String &msg)
{
	if (task == nullptr)
	{
		return;
	}
	task->error_message = msg;
	task->status.store(HoudiniTask::FAILED, std::memory_order_release);
}

godot::Ref<GodotHAPI::HoudiniTask> make_noop(const godot::String &desc, HAPI_NodeId nid)
{
	godot::Ref<HoudiniTask> task;
	task.instantiate();
	task->description = desc;
	task->node_id = nid;
	task->status.store(HoudiniTask::COMPLETED, std::memory_order_release);
	return task;
}

} // namespace GodotHAPI::Util::Task
