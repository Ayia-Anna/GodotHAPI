#ifndef GODOT_HAPI_TASK_SCHEDULER_H
#define GODOT_HAPI_TASK_SCHEDULER_H

#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/variant/array.hpp>

#include "houdini_task.h"

class HoudiniSessionManager;

namespace GodotHAPI
{
class HoudiniTaskScheduler
{
public:
	HoudiniTaskScheduler();
	~HoudiniTaskScheduler();

	// Lifecycle — tied to the HAPI session
	void start(HoudiniSessionManager *mgr);
	void stop();

	// Submit a task to the queue, returns the same task for polling
	godot::Ref<HoudiniTask> submit(godot::Ref<HoudiniTask> task);

	// Lifecycle controls (UE v3 Cookable style pause & cancellation)
	void set_paused(bool p_paused);
	bool is_paused() const;
	int cancel_pending_tasks();
	bool cancel_task(godot::Ref<HoudiniTask> task);
	int cancel_tasks_for_node(HAPI_NodeId node_id);

	// Query methods for UI (callable from main thread)
	int get_pending_count();
	godot::Ref<HoudiniTask> get_current_task();
	godot::Array get_pending_tasks();
	godot::Array get_completed_history();
	void clear_completed_history();

private:
	void worker_loop();

	std::thread worker_thread;
	std::mutex queue_mutex;
	std::condition_variable queue_cv;
	std::deque<godot::Ref<HoudiniTask>> task_queue;

	std::atomic<bool> running{false};
	std::atomic<bool> paused{false};
	HoudiniSessionManager *session_mgr = nullptr;

	// Tracking for UI queries
	std::mutex current_task_mutex;
	godot::Ref<HoudiniTask> current_task;

	std::mutex history_mutex;
	std::deque<godot::Ref<HoudiniTask>> completed_history;
	static const int MAX_HISTORY = 64;
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_TASK_SCHEDULER_H
