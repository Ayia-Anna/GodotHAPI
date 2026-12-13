#include "houdini_task_scheduler.h"

#include "houdini_session_manager.h"
#include "util/log/log.h"

namespace GodotHAPI
{
HoudiniTaskScheduler::HoudiniTaskScheduler() {}

HoudiniTaskScheduler::~HoudiniTaskScheduler()
{
	if (running.load())
	{
		stop();
	}
}

void HoudiniTaskScheduler::start(HoudiniSessionManager *mgr)
{
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		if (running.load(std::memory_order_acquire))
		{
			return;
		}
		session_mgr = mgr;
		paused.store(false, std::memory_order_release);
		running.store(true, std::memory_order_release);
	}
	worker_thread = std::thread(&HoudiniTaskScheduler::worker_loop, this);

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Task scheduler started.");
}

void HoudiniTaskScheduler::stop()
{
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		if (!running.load(std::memory_order_acquire))
		{
			return;
		}
		running.store(false, std::memory_order_release);
		paused.store(false, std::memory_order_release);
	}
	queue_cv.notify_all();

	if (worker_thread.joinable())
	{
		worker_thread.join();
	}

	// Fail any remaining queued tasks and drop captured lambdas immediately.
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		for (godot::Ref<HoudiniTask> &task : task_queue)
		{
			task->error_message = "Scheduler stopped before task could execute.";
			task->work_fn = nullptr;
			task->status.store(HoudiniTask::FAILED, std::memory_order_release);
		}
		task_queue.clear();
	}

	{
		std::lock_guard<std::mutex> lock(current_task_mutex);
		current_task = godot::Ref<HoudiniTask>();
	}

	session_mgr = nullptr;

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Task scheduler stopped.");
}

godot::Ref<HoudiniTask> HoudiniTaskScheduler::submit(godot::Ref<HoudiniTask> task)
{
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		if (!running.load(std::memory_order_acquire))
		{
			task->error_message = "Scheduler is not running. Is the session active?";
			task->work_fn = nullptr;
			task->status.store(HoudiniTask::FAILED, std::memory_order_release);
			return task;
		}
		task_queue.push_back(task);
	}
	queue_cv.notify_one();

	return task;
}

void HoudiniTaskScheduler::set_paused(bool p_paused)
{
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		paused.store(p_paused, std::memory_order_release);
	}
	if (!p_paused)
	{
		queue_cv.notify_all();
	}
	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, p_paused ? "Task scheduler paused." : "Task scheduler resumed.");
}

bool HoudiniTaskScheduler::is_paused() const { return paused.load(std::memory_order_acquire); }

int HoudiniTaskScheduler::cancel_pending_tasks()
{
	std::deque<godot::Ref<HoudiniTask>> cancelled;
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		cancelled.swap(task_queue);
	}

	const int count = static_cast<int>(cancelled.size());
	for (godot::Ref<HoudiniTask> &task : cancelled)
	{
		task->error_message = "Task cancelled.";
		task->work_fn = nullptr;
		task->status.store(HoudiniTask::CANCELLED, std::memory_order_release);
	}

	if (count > 0)
	{
		std::lock_guard<std::mutex> lock(history_mutex);
		for (godot::Ref<HoudiniTask> &task : cancelled)
		{
			completed_history.push_back(task);
		}
		while (static_cast<int>(completed_history.size()) > MAX_HISTORY)
		{
			completed_history.pop_front();
		}
		GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Cancelled " + godot::String::num_int64(count) + " pending task(s).");
	}

	return count;
}

bool HoudiniTaskScheduler::cancel_task(godot::Ref<HoudiniTask> task)
{
	if (!task.is_valid())
	{
		return false;
	}

	bool found = false;
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		for (auto it = task_queue.begin(); it != task_queue.end(); ++it)
		{
			if (it->ptr() == task.ptr())
			{
				task_queue.erase(it);
				found = true;
				break;
			}
		}
	}

	if (found)
	{
		task->error_message = "Task cancelled.";
		task->work_fn = nullptr;
		task->status.store(HoudiniTask::CANCELLED, std::memory_order_release);

		std::lock_guard<std::mutex> lock(history_mutex);
		completed_history.push_back(task);
		while (static_cast<int>(completed_history.size()) > MAX_HISTORY)
		{
			completed_history.pop_front();
		}
	}

	return found;
}

int HoudiniTaskScheduler::cancel_tasks_for_node(HAPI_NodeId node_id)
{
	if (node_id < 0)
	{
		return 0;
	}

	std::deque<godot::Ref<HoudiniTask>> cancelled;
	{
		std::lock_guard<std::mutex> lock(queue_mutex);
		for (auto it = task_queue.begin(); it != task_queue.end();)
		{
			if ((*it)->node_id == node_id)
			{
				cancelled.push_back(*it);
				it = task_queue.erase(it);
			}
			else
			{
				++it;
			}
		}
	}

	const int count = static_cast<int>(cancelled.size());
	for (godot::Ref<HoudiniTask> &task : cancelled)
	{
		task->error_message = "Task cancelled for node.";
		task->work_fn = nullptr;
		task->status.store(HoudiniTask::CANCELLED, std::memory_order_release);
	}

	if (count > 0)
	{
		std::lock_guard<std::mutex> lock(history_mutex);
		for (godot::Ref<HoudiniTask> &task : cancelled)
		{
			completed_history.push_back(task);
		}
		while (static_cast<int>(completed_history.size()) > MAX_HISTORY)
		{
			completed_history.pop_front();
		}
	}

	return count;
}

void HoudiniTaskScheduler::worker_loop()
{
	while (running.load())
	{
		godot::Ref<HoudiniTask> task;

		// Wait for a task (and stay idle while paused)
		{
			std::unique_lock<std::mutex> lock(queue_mutex);
			queue_cv.wait(lock, [this] { return !running.load() || (!paused.load(std::memory_order_acquire) && !task_queue.empty()); });

			if (!running.load())
			{
				break;
			}

			if (paused.load(std::memory_order_acquire) || task_queue.empty())
			{
				continue;
			}

			task = task_queue.front();
			task_queue.pop_front();
		}

		// Set as current task
		{
			std::lock_guard<std::mutex> lock(current_task_mutex);
			current_task = task;
		}

		// Execute the task
		task->status.store(HoudiniTask::RUNNING, std::memory_order_release);

		godot::Variant result;
		bool failed = false;

		result = task->execute(session_mgr);

		// Check if the work function set FAILED status directly (e.g. via error_message)
		if (task->status.load(std::memory_order_acquire) == HoudiniTask::FAILED)
		{
			failed = true;
		}

		if (!failed)
		{
			task->result = result;
			task->status.store(HoudiniTask::COMPLETED, std::memory_order_release);
		}

		// Clear current task
		{
			std::lock_guard<std::mutex> lock(current_task_mutex);
			current_task = godot::Ref<HoudiniTask>();
		}

		// Add to completed history
		{
			std::lock_guard<std::mutex> lock(history_mutex);
			completed_history.push_back(task);
			while (static_cast<int>(completed_history.size()) > MAX_HISTORY)
			{
				completed_history.pop_front();
			}
		}
	}
}

int HoudiniTaskScheduler::get_pending_count()
{
	std::lock_guard<std::mutex> lock(queue_mutex);
	return static_cast<int>(task_queue.size());
}

godot::Ref<HoudiniTask> HoudiniTaskScheduler::get_current_task()
{
	std::lock_guard<std::mutex> lock(current_task_mutex);
	return current_task;
}

godot::Array HoudiniTaskScheduler::get_pending_tasks()
{
	godot::Array arr;
	std::lock_guard<std::mutex> lock(queue_mutex);
	for (const godot::Ref<HoudiniTask> &task : task_queue)
	{
		arr.push_back(task);
	}
	return arr;
}

godot::Array HoudiniTaskScheduler::get_completed_history()
{
	godot::Array arr;
	std::lock_guard<std::mutex> lock(history_mutex);
	for (const godot::Ref<HoudiniTask> &task : completed_history)
	{
		arr.push_back(task);
	}
	return arr;
}

void HoudiniTaskScheduler::clear_completed_history()
{
	std::lock_guard<std::mutex> lock(history_mutex);
	completed_history.clear();
}

} // namespace GodotHAPI
