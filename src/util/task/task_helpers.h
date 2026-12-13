#ifndef GODOT_HAPI_UTIL_TASK_HELPERS_H
#define GODOT_HAPI_UTIL_TASK_HELPERS_H

#include "houdini_task.h"

#include <functional>

#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>

class HoudiniSessionManager;

namespace GodotHAPI::Util::Task
{

// Create a task that is already failed with the given message.
godot::Ref<GodotHAPI::HoudiniTask> make_failed(const godot::String &msg, const godot::String &desc = "", HAPI_NodeId nid = -1);

// Create a task, set metadata, assign work_fn, and submit it to the scheduler.
godot::Ref<GodotHAPI::HoudiniTask> submit(const godot::String &desc, HAPI_NodeId nid,
								   std::function<godot::Variant(HoudiniSessionManager *)> fn);

// The same, but the work function is handed its own task so it can fail it.
//
// submit() can only report a result, so work that goes wrong has to encode that in the value
// it returns, and every caller has to know the encoding. Work submitted here calls fail() and
// the task is FAILED, which is what a script's null check already looks for.
godot::Ref<GodotHAPI::HoudiniTask> submit_failable(const godot::String &desc, HAPI_NodeId nid,
								   std::function<godot::Variant(HoudiniSessionManager *, GodotHAPI::HoudiniTask *)> fn);

// Mark a running task failed from inside its own work function.
void fail(GodotHAPI::HoudiniTask *task, const godot::String &msg);

// Create a task that is already completed with a null result (used for cache-hit early returns).
godot::Ref<GodotHAPI::HoudiniTask> make_noop(const godot::String &desc, HAPI_NodeId nid = -1);

} // namespace GodotHAPI::Util::Task

#endif // GODOT_HAPI_UTIL_TASK_HELPERS_H
