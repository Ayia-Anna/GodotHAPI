#ifndef GODOT_HAPI_API_H
#define GODOT_HAPI_API_H

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/mesh_instance3d.hpp>
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/classes/project_settings.hpp>
#include <godot_cpp/core/class_db.hpp>

#include "houdini_session_manager.h"
#include "houdini_task.h"
#include "houdini_task_scheduler.h"

#include "hapi/houdini_api.h"

namespace GodotHAPI
{
class HoudiniEngine : public godot::Object
{
	GDCLASS(HoudiniEngine, Object);

private:
	static HoudiniEngine *singleton;
	HoudiniSessionManager session_mgr;
	HoudiniTaskScheduler scheduler;

public:
	// Session types exposed to GDScript, mirroring HoudiniSessionManager::SessionType.
	// Only these three can be started; the manager's Existing* types are reserved.
	enum SessionType
	{
		SESSION_IN_PROCESS = HoudiniSessionManager::InProcess,
		SESSION_NAMED_PIPE = HoudiniSessionManager::NewNamedPipe,
		SESSION_TCP_SOCKET = HoudiniSessionManager::NewTCPSocket,
	};

	// connection_data is the pipe or shared memory name, or the port for TCP sessions.
	bool start_session(int connection_type = SESSION_NAMED_PIPE, const godot::String &connection_data = DEFAULT_NAMED_PIPE);
	bool stop_session();
	bool is_session_active();
	HoudiniSessionManager *get_session_manager();
	void set_houdini_installation_path(const godot::String &path);
	godot::String get_houdini_installation_path() const;

	// Get dictionary of all loaded HDA libraries with their assets
	godot::Dictionary get_hda_libraries();

	// Load an HDA/OTL library (file or Expanded HDA directory) directly into the active session.
	// Returns { ok, library_id, file_path, assets, error }.
	godot::Dictionary load_hda_library(const godot::String &file_path, bool load_from_memory = false, bool allow_overwrite = true);

	// Task scheduler & lifecycle controls
	godot::Ref<HoudiniTask> submit_task(godot::Ref<HoudiniTask> task);
	int get_task_pending_count();
	godot::Ref<HoudiniTask> get_current_task();
	godot::Array get_pending_tasks();
	godot::Array get_completed_task_history();
	void clear_completed_task_history();
	void set_cooking_paused(bool paused);
	bool is_cooking_paused() const;
	int cancel_pending_tasks();
	bool cancel_task(godot::Ref<HoudiniTask> task);
	int cancel_tasks_for_node(int node_id);
	bool interrupt_cook();

	static HoudiniEngine *get_singleton();

	static void _bind_methods(); // Function to bind methods to Godot

	HoudiniEngine();
	~HoudiniEngine();
};
} // Namespace GodotHAPI

VARIANT_ENUM_CAST(GodotHAPI::HoudiniEngine::SessionType);

#endif // GODOT_HAPI_API_H