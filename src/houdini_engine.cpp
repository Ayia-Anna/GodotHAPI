#include "houdini_engine.h"

#include "hapi/houdini_platform.h"
#include "util/geo/input.h"
#include "util/geo/output.h"
#include "util/geo/transform.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/parm/set_parms.h"

#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <vector>

namespace GodotHAPI
{
namespace
{
// Project setting holding the Houdini install GodotHAPI talks to.
const char *HOUDINI_PATH_SETTING = "godot_hapi/houdini_installation_path";
} // namespace

HoudiniEngine *HoudiniEngine::singleton = nullptr;

HoudiniEngine::HoudiniEngine() : session_mgr()
{
	singleton = this;

	// Resolve $HFS before seeding the setting, so an installation selected in the
	// launching shell is not shadowed by this platform's default.
	godot::ProjectSettings *project_settings = godot::ProjectSettings::get_singleton();
	if (!project_settings->has_setting(HOUDINI_PATH_SETTING))
	{
		project_settings->set_setting(HOUDINI_PATH_SETTING, HoudiniPlatform::get_houdini_path());
	}

	HoudiniPlatform::set_env_vars();
}

HoudiniEngine::~HoudiniEngine()
{
	// Stop scheduler first — worker thread must exit before session cleanup.
	scheduler.stop();
	scheduler.clear_completed_history();

	if (session_mgr.is_session_active())
	{
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, godot::String("HoudiniEngine destructor: Stopping active session"));
		session_mgr.stop_session();
	}

	if (singleton == this)
	{
		singleton = nullptr;
	}
}

HoudiniEngine *HoudiniEngine::get_singleton() { return singleton; }

bool HoudiniEngine::start_session(int connection_type, const godot::String &connection_data)
{
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, connection_data);

	// connection_type comes straight from GDScript, so check it names a session
	// type we can actually start before casting it to the enum.
	if (!HoudiniSessionManager::is_supported_session_type(connection_type))
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, godot::String("Unsupported session type ") + godot::String::num_int64(connection_type) +
				". Use HoudiniEngine.SESSION_IN_PROCESS, SESSION_NAMED_PIPE or SESSION_TCP_SOCKET.");
		return false;
	}

	HoudiniSessionManager::SessionType session_type = static_cast<HoudiniSessionManager::SessionType>(connection_type);

	// Convert Godot string to std::string
	std::string connection_data_str = std::string(connection_data.utf8().get_data());

	bool success = session_mgr.start_session(session_type, connection_data_str);
	if (success)
	{
		scheduler.start(&session_mgr);
	}
	return success;
}

bool HoudiniEngine::stop_session()
{
	scheduler.stop();
	return session_mgr.stop_session();
}

bool HoudiniEngine::is_session_active() { return session_mgr.is_session_active(); }

HoudiniSessionManager *HoudiniEngine::get_session_manager() { return &session_mgr; }

void HoudiniEngine::set_houdini_installation_path(const godot::String &path)
{
	godot::ProjectSettings *project_settings = godot::ProjectSettings::get_singleton();
	project_settings->set_setting(HOUDINI_PATH_SETTING, path);
}

godot::String HoudiniEngine::get_houdini_installation_path() const
{
	// Resolved the same way the loader resolves it, so the setting, $HFS and this
	// platform's default are consulted in that order. Reading the setting directly
	// would hand back an empty string when it is set but blank, and an empty prefix
	// makes every library look built-in in get_hda_libraries().
	return godot::String(HoudiniPlatform::get_houdini_path());
}

godot::Dictionary HoudiniEngine::get_hda_libraries()
{
	godot::Dictionary result;

	if (!session_mgr.is_session_active())
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, godot::String("Session is not active. Cannot get HDA libraries."));
		return result;
	}

	HAPI_Result res = HAPI_RESULT_SUCCESS;

	// Get loaded library count
	int library_count = 0;
	res = HoudiniApi::GetLoadedAssetLibraryCount(session_mgr.get_session(), &library_count);
	if (res != HAPI_RESULT_SUCCESS || library_count == 0)
	{
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, godot::String("No asset libraries loaded"));
		return result;
	}

	// Get library IDs
	std::vector<HAPI_AssetLibraryId> library_ids(library_count);
	res = HoudiniApi::GetAssetLibraryIds(session_mgr.get_session(), library_ids.data(), 0, library_count);
	if (res != HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, godot::String("Failed to get asset library IDs"));
		return result;
	}

	// Get Houdini installation path for filtering built-in libraries
	godot::String houdini_install_path = get_houdini_installation_path().to_lower();
	// Normalize path separators to forward slashes for comparison
	houdini_install_path = houdini_install_path.replace("\\", "/");

	// Additional common Houdini built-in paths to filter
	godot::PackedStringArray builtin_paths;
	builtin_paths.append(houdini_install_path);
	builtin_paths.append(houdini_install_path + "/houdini");
	builtin_paths.append(houdini_install_path + "/otls");
	if (houdini_install_path.contains("program files"))
	{
		// Also check version without "program files" (sometimes reported differently)
		godot::String alt_path = houdini_install_path.replace("program files", "progra~1");
		builtin_paths.append(alt_path);
	}

	// For each library, get library info and assets (filter out built-in libraries)
	for (int i = 0; i < library_count; i++)
	{
		godot::Dictionary library_info;

		// Get library file path
		HAPI_StringHandle file_path_handle = 0;
		res = HoudiniApi::GetAssetLibraryFilePath(session_mgr.get_session(), library_ids[i], &file_path_handle);
		if (res != HAPI_RESULT_SUCCESS)
		{
			// Skip libraries where we can't get the file path
			continue;
		}

		godot::String full_path = GodotHAPI::Util::Hapi::get_godot_string(session_mgr.get_session(), file_path_handle);
		if (!full_path.is_empty())
		{
			// Filter out built-in Houdini libraries by checking if path starts with any known Houdini directories
			godot::String normalized_path = full_path.to_lower().replace("\\", "/");
			bool is_builtin = false;
			for (int j = 0; j < builtin_paths.size(); j++)
			{
				if (normalized_path.begins_with(builtin_paths[j]))
				{
					is_builtin = true;
					break;
				}
			}

			// Skip built-in Houdini libraries
			if (is_builtin)
			{
				continue;
			}

			library_info["file_path"] = full_path;

			// Extract library name from file path
			library_info["name"] = full_path.get_file().get_basename();
		}

		library_info["id"] = library_ids[i];

		// Get asset count for this library
		int asset_count = 0;
		res = HoudiniApi::GetAvailableAssetCount(session_mgr.get_session(), library_ids[i], &asset_count);
		library_info["asset_count"] = asset_count;

		// Get asset names
		godot::PackedStringArray assets;
		if (res == HAPI_RESULT_SUCCESS && asset_count > 0)
		{
			std::vector<HAPI_StringHandle> asset_name_handles(asset_count);
			res = HoudiniApi::GetAvailableAssets(session_mgr.get_session(), library_ids[i], asset_name_handles.data(), asset_count);
			if (res == HAPI_RESULT_SUCCESS)
			{
				// Convert string handles to actual strings
				for (int j = 0; j < asset_count; j++)
				{
					godot::String asset_name = GodotHAPI::Util::Hapi::get_godot_string(session_mgr.get_session(), asset_name_handles[j]);
					if (!asset_name.is_empty())
					{
						assets.append(asset_name);
					}
				}
			}
		}

		library_info["assets"] = assets;

		// Use library name as key, fallback to ID if name not available
		godot::String key = library_info.has("name") ? library_info["name"] : godot::Variant(godot::String::num_int64(library_ids[i]));
		result[key] = library_info;
	}

	return result;
}

godot::Dictionary HoudiniEngine::load_hda_library(const godot::String &file_path, bool load_from_memory, bool allow_overwrite)
{
	godot::Dictionary result;
	result["ok"] = false;
	result["library_id"] = -1;
	result["file_path"] = file_path;
	result["assets"] = godot::PackedStringArray();
	result["error"] = "";

	godot::String resolved_path = GodotHAPI::Util::Node::resolve_godot_path(file_path);
	result["file_path"] = resolved_path;

	if (resolved_path.is_empty())
	{
		result["error"] = "HDA file path is empty.";
		return result;
	}

	godot::PackedByteArray memory_buffer;
	if (load_from_memory)
	{
		if (godot::DirAccess::dir_exists_absolute(resolved_path))
		{
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE,
					"Path is an Expanded HDA directory; loading from filesystem instead of memory: " + resolved_path);
		}
		else if (godot::FileAccess::file_exists(resolved_path))
		{
			memory_buffer = godot::FileAccess::get_file_as_bytes(resolved_path);
			if (memory_buffer.is_empty())
			{
				godot::String err = "Failed to read HDA bytes from '" + resolved_path + "'.";
				result["error"] = err;
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, err);
				return result;
			}
		}
		else
		{
			godot::String err = "HDA file does not exist: " + resolved_path;
			result["error"] = err;
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, err);
			return result;
		}
	}

	HAPI_AssetLibraryId library_id = -1;
	godot::PackedStringArray asset_names;
	godot::String error_msg;
	bool ok = GodotHAPI::Util::Node::load_asset_library(&session_mgr, resolved_path, memory_buffer, allow_overwrite, library_id, asset_names, error_msg);

	result["ok"] = ok;
	result["library_id"] = library_id;
	result["assets"] = asset_names;
	result["error"] = error_msg;
	return result;
}

godot::Ref<HoudiniTask> HoudiniEngine::submit_task(godot::Ref<HoudiniTask> task) { return scheduler.submit(task); }

int HoudiniEngine::get_task_pending_count() { return scheduler.get_pending_count(); }

godot::Ref<HoudiniTask> HoudiniEngine::get_current_task() { return scheduler.get_current_task(); }

godot::Array HoudiniEngine::get_pending_tasks() { return scheduler.get_pending_tasks(); }

godot::Array HoudiniEngine::get_completed_task_history() { return scheduler.get_completed_history(); }

void HoudiniEngine::clear_completed_task_history() { scheduler.clear_completed_history(); }

void HoudiniEngine::set_cooking_paused(bool paused) { scheduler.set_paused(paused); }

bool HoudiniEngine::is_cooking_paused() const { return scheduler.is_paused(); }

int HoudiniEngine::cancel_pending_tasks() { return scheduler.cancel_pending_tasks(); }

bool HoudiniEngine::cancel_task(godot::Ref<HoudiniTask> task) { return scheduler.cancel_task(task); }

int HoudiniEngine::cancel_tasks_for_node(int node_id) { return scheduler.cancel_tasks_for_node(static_cast<HAPI_NodeId>(node_id)); }

bool HoudiniEngine::interrupt_cook()
{
	if (!session_mgr.is_session_active())
	{
		return false;
	}
	HAPI_Result res = HoudiniApi::Interrupt(session_mgr.get_session());
	if (res == HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Sent cook interrupt to Houdini Engine.");
		return true;
	}
	return false;
}

void HoudiniEngine::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("start_session", "connection_type", "connection_data"), &HoudiniEngine::start_session);
	godot::ClassDB::bind_method(godot::D_METHOD("stop_session"), &HoudiniEngine::stop_session);
	godot::ClassDB::bind_method(godot::D_METHOD("is_session_active"), &HoudiniEngine::is_session_active);
	godot::ClassDB::bind_method(godot::D_METHOD("set_houdini_installation_path", "path"), &HoudiniEngine::set_houdini_installation_path);
	godot::ClassDB::bind_method(godot::D_METHOD("get_houdini_installation_path"), &HoudiniEngine::get_houdini_installation_path);
	godot::ClassDB::bind_method(godot::D_METHOD("get_hda_libraries"), &HoudiniEngine::get_hda_libraries);
	godot::ClassDB::bind_method(godot::D_METHOD("load_hda_library", "file_path", "load_from_memory", "allow_overwrite"), &HoudiniEngine::load_hda_library,
			DEFVAL(false), DEFVAL(true));

	// Task scheduler & lifecycle controls
	godot::ClassDB::bind_method(godot::D_METHOD("submit_task", "task"), &HoudiniEngine::submit_task);
	godot::ClassDB::bind_method(godot::D_METHOD("get_task_pending_count"), &HoudiniEngine::get_task_pending_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_current_task"), &HoudiniEngine::get_current_task);
	godot::ClassDB::bind_method(godot::D_METHOD("get_pending_tasks"), &HoudiniEngine::get_pending_tasks);
	godot::ClassDB::bind_method(godot::D_METHOD("get_completed_task_history"), &HoudiniEngine::get_completed_task_history);
	godot::ClassDB::bind_method(godot::D_METHOD("clear_completed_task_history"), &HoudiniEngine::clear_completed_task_history);
	godot::ClassDB::bind_method(godot::D_METHOD("set_cooking_paused", "paused"), &HoudiniEngine::set_cooking_paused);
	godot::ClassDB::bind_method(godot::D_METHOD("is_cooking_paused"), &HoudiniEngine::is_cooking_paused);
	godot::ClassDB::bind_method(godot::D_METHOD("cancel_pending_tasks"), &HoudiniEngine::cancel_pending_tasks);
	godot::ClassDB::bind_method(godot::D_METHOD("cancel_task", "task"), &HoudiniEngine::cancel_task);
	godot::ClassDB::bind_method(godot::D_METHOD("cancel_tasks_for_node", "node_id"), &HoudiniEngine::cancel_tasks_for_node);
	godot::ClassDB::bind_method(godot::D_METHOD("interrupt_cook"), &HoudiniEngine::interrupt_cook);

	godot::ClassDB::bind_static_method("HoudiniEngine", godot::D_METHOD("get_singleton"), &HoudiniEngine::get_singleton);

	// So GDScript can say HoudiniEngine.SESSION_NAMED_PIPE instead of a bare 2.
	BIND_ENUM_CONSTANT(SESSION_IN_PROCESS);
	BIND_ENUM_CONSTANT(SESSION_NAMED_PIPE);
	BIND_ENUM_CONSTANT(SESSION_TCP_SOCKET);
}
} // namespace GodotHAPI
