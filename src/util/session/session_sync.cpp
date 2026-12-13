#include "util/session/session_sync.h"

#include "hapi/houdini_api.h"
#include "hego_api.h"
#include "hego_session_manager.h"
#include "util/hego_util.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/os.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <functional>
#include <string>

using HEGo::Util::Task::fail;
using HEGo::Util::Task::make_failed;
using HEGo::Util::Task::submit_failable;

namespace HEGo
{
namespace
{
godot::Ref<HEGoTask> submit_sync_task(const godot::String &description, std::function<godot::Variant(HEGoSessionManager *, HEGoTask *)> work)
{
	HEGoAPI *api = HEGoAPI::get_singleton();
	if (api == nullptr)
	{
		return make_failed("HEGoAPI singleton is not available.", description);
	}
	HEGoSessionManager *mgr = api->get_session_manager();
	if (mgr == nullptr || !mgr->is_session_active())
	{
		return make_failed("Cannot execute '" + description + "' - Houdini session is not active.", description);
	}
	return submit_failable(description, -1, std::move(work));
}

godot::String license_to_string(HAPI_License lic)
{
	switch (lic)
	{
		case HAPI_LICENSE_HOUDINI_ENGINE:
			return "Houdini Engine";
		case HAPI_LICENSE_HOUDINI:
			return "Houdini Core";
		case HAPI_LICENSE_HOUDINI_FX:
			return "Houdini FX";
		case HAPI_LICENSE_HOUDINI_ENGINE_INDIE:
			return "Houdini Engine Indie";
		case HAPI_LICENSE_HOUDINI_INDIE:
			return "Houdini Indie";
		case HAPI_LICENSE_HOUDINI_ENGINE_UNITY_UNREAL:
			return "Houdini Engine Unity/Unreal";
		case HAPI_LICENSE_HOUDINI_EDUCATION:
			return "Houdini Education";
		case HAPI_LICENSE_HOUDINI_ENGINE_EDUCATION:
			return "Houdini Engine Education";
		default:
			return "None";
	}
}

HAPI_License query_active_license(HEGoSessionManager *mgr)
{
	if (mgr == nullptr || !mgr->is_session_active())
	{
		return HAPI_LICENSE_NONE;
	}
	int raw_lic = static_cast<int>(HAPI_LICENSE_NONE);
	if (HoudiniApi::GetSessionEnvInt(mgr->get_session(), HAPI_SESSIONENVINT_LICENSE, &raw_lic) == HAPI_RESULT_SUCCESS)
	{
		return static_cast<HAPI_License>(raw_lic);
	}
	return HAPI_LICENSE_NONE;
}
} // namespace

godot::Ref<HEGoTask> HEGoSessionSync::save_hip_file(godot::String file_path, bool lock_nodes)
{
	if (file_path.is_empty())
	{
		return make_failed("Destination HIP file path is empty.", "Save HIP");
	}

	const godot::String resolved = HEGo::Util::Node::resolve_godot_path(file_path);
	const godot::String parent_dir = resolved.get_base_dir();
	if (!parent_dir.is_empty())
	{
		godot::DirAccess::make_dir_recursive_absolute(parent_dir);
	}

	return submit_sync_task("Save HIP " + resolved.get_file(), [resolved, lock_nodes](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
		HAPI_Session *session = mgr->get_session();
		const godot::CharString path_cs = resolved.utf8();
		if (HoudiniApi::SaveHIPFile(session, path_cs.get_data(), lock_nodes) != HAPI_RESULT_SUCCESS)
		{
			const godot::String err = "Failed to save HIP file '" + resolved + "': " + HEGo::Util::Hapi::get_last_error(session).c_str();
			fail(task, err);
			HEGo::Util::Log::error(HEGo::Util::Log::Category::SESSION, err);
			return false;
		}
		HEGo::Util::Log::info(HEGo::Util::Log::Category::SESSION, "Saved Houdini HIP scene to: " + resolved);
		return true;
	});
}

godot::Ref<HEGoTask> HEGoSessionSync::load_hip_file(godot::String file_path, bool cook_on_load)
{
	if (file_path.is_empty())
	{
		return make_failed("Source HIP file path is empty.", "Load HIP");
	}

	const godot::String resolved = HEGo::Util::Node::resolve_godot_path(file_path);
	if (!godot::FileAccess::file_exists(resolved))
	{
		return make_failed("HIP file does not exist: " + resolved, "Load HIP");
	}

	return submit_sync_task("Load HIP " + resolved.get_file(), [resolved, cook_on_load](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
		HAPI_Session *session = mgr->get_session();
		const godot::CharString path_cs = resolved.utf8();
		if (HoudiniApi::LoadHIPFile(session, path_cs.get_data(), cook_on_load) != HAPI_RESULT_SUCCESS)
		{
			const godot::String err = "Failed to load HIP file '" + resolved + "': " + HEGo::Util::Hapi::get_last_error(session).c_str();
			fail(task, err);
			HEGo::Util::Log::error(HEGo::Util::Log::Category::SESSION, err);
			return false;
		}
		mgr->wait_for_ready();
		HEGo::Util::Log::info(HEGo::Util::Log::Category::SESSION, "Loaded Houdini HIP scene: " + resolved);
		return true;
	});
}

godot::Ref<HEGoTask> HEGoSessionSync::set_session_sync_enabled(bool enabled)
{
	return submit_sync_task(enabled ? "Enable Session Sync" : "Disable Session Sync",
			[enabled](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
				HAPI_Session *session = mgr->get_session();
				if (HoudiniApi::SetSessionSync(session, enabled) != HAPI_RESULT_SUCCESS)
				{
					const godot::String err =
							godot::String("Failed to set Session Sync state: ") + HEGo::Util::Hapi::get_last_error(session).c_str();
					fail(task, err);
					HEGo::Util::Log::error(HEGo::Util::Log::Category::SESSION, err);
					return false;
				}
				return true;
			});
}

godot::Ref<HEGoTask> HEGoSessionSync::get_session_sync_info()
{
	return submit_sync_task("Get Session Sync Info", [](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
		godot::Dictionary out;
		HAPI_Session *session = mgr->get_session();
		HAPI_SessionSyncInfo info = HoudiniApi::SessionSyncInfo_Create();
		if (HoudiniApi::GetSessionSyncInfo(session, &info) != HAPI_RESULT_SUCCESS)
		{
			const godot::String err =
					godot::String("Failed to query Session Sync info: ") + HEGo::Util::Hapi::get_last_error(session).c_str();
			fail(task, err);
			out["ok"] = false;
			return out;
		}
		out["ok"] = true;
		out["cook_using_houdini_time"] = static_cast<bool>(info.cookUsingHoudiniTime);
		out["sync_viewport"] = static_cast<bool>(info.syncViewport);
		return out;
	});
}

godot::Ref<HEGoTask> HEGoSessionSync::set_session_sync_info(bool cook_using_houdini_time, bool sync_viewport)
{
	return submit_sync_task("Set Session Sync Info",
			[cook_using_houdini_time, sync_viewport](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
				HAPI_Session *session = mgr->get_session();
				HAPI_SessionSyncInfo info = HoudiniApi::SessionSyncInfo_Create();
				info.cookUsingHoudiniTime = cook_using_houdini_time;
				info.syncViewport = sync_viewport;
				if (HoudiniApi::SetSessionSyncInfo(session, &info) != HAPI_RESULT_SUCCESS)
				{
					const godot::String err =
							godot::String("Failed to set Session Sync info: ") + HEGo::Util::Hapi::get_last_error(session).c_str();
					fail(task, err);
					HEGo::Util::Log::error(HEGo::Util::Log::Category::SESSION, err);
					return false;
				}
				return true;
			});
}

godot::Ref<HEGoTask> HEGoSessionSync::get_time()
{
	return submit_sync_task("Get Houdini Time", [](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
		double t = 0.0;
		HAPI_Session *session = mgr->get_session();
		if (HoudiniApi::GetTime(session, &t) != HAPI_RESULT_SUCCESS)
		{
			fail(task, godot::String("Failed to read Houdini time: ") + HEGo::Util::Hapi::get_last_error(session).c_str());
			return 0.0;
		}
		return t;
	});
}

godot::Ref<HEGoTask> HEGoSessionSync::set_time(double time_seconds)
{
	return submit_sync_task("Set Houdini Time", [time_seconds](HEGoSessionManager *mgr, HEGoTask *task) -> godot::Variant {
		HAPI_Session *session = mgr->get_session();
		if (HoudiniApi::SetTime(session, time_seconds) != HAPI_RESULT_SUCCESS)
		{
			fail(task, godot::String("Failed to set Houdini time: ") + HEGo::Util::Hapi::get_last_error(session).c_str());
			return false;
		}
		return true;
	});
}

void HEGoSessionSync::configure_shared_memory(int64_t buffer_size_mb, bool use_ring_buffer)
{
	HEGoAPI *api = HEGoAPI::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr)
	{
		return;
	}
	const int64_t clamped_mb = std::max<int64_t>(16, buffer_size_mb);
	api->get_session_manager()->set_shared_memory_options(clamped_mb, use_ring_buffer);
}

godot::Dictionary HEGoSessionSync::get_session_status() const
{
	godot::Dictionary status;
	HEGoAPI *api = HEGoAPI::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr)
	{
		status["active"] = false;
		return status;
	}

	HEGoSessionManager *mgr = api->get_session_manager();
	const bool active = mgr->is_session_active();
	status["active"] = active;
	status["session_type"] = static_cast<int>(mgr->get_session_type());
	status["connection_data"] = godot::String::utf8(mgr->get_connection_data().c_str());
	status["owns_server"] = mgr->owns_server();
	status["shm_buffer_size_mb"] = mgr->get_shared_memory_buffer_size_mb();
	status["shm_ring_buffer"] = mgr->is_shared_memory_ring_buffer();
	status["houdini_path"] = api->get_houdini_installation_path();
	status["license"] = active ? license_to_string(query_active_license(mgr)) : godot::String("Inactive");
	return status;
}

godot::String HEGoSessionSync::get_recommended_hip_extension() const
{
	HEGoAPI *api = HEGoAPI::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr)
	{
		return ".hip";
	}
	const HAPI_License lic = query_active_license(api->get_session_manager());
	if (lic == HAPI_LICENSE_HOUDINI_INDIE || lic == HAPI_LICENSE_HOUDINI_ENGINE_INDIE)
	{
		return ".hiplc";
	}
	if (lic == HAPI_LICENSE_HOUDINI_EDUCATION || lic == HAPI_LICENSE_HOUDINI_ENGINE_EDUCATION)
	{
		return ".hipnc";
	}
	return ".hip";
}

godot::String HEGoSessionSync::get_temp_hip_path(godot::String prefix) const
{
	godot::String temp_dir;
	godot::OS *os = godot::OS::get_singleton();
	if (os != nullptr)
	{
		temp_dir = os->get_environment("TEMP");
		if (temp_dir.is_empty())
		{
			temp_dir = os->get_environment("TMPDIR");
		}
		if (temp_dir.is_empty())
		{
			temp_dir = os->get_cache_dir();
		}
	}
	if (temp_dir.is_empty())
	{
		temp_dir = "/tmp";
	}
	const godot::String safe_prefix = prefix.is_empty() ? godot::String("hego_debug") : prefix;
	const int64_t stamp = static_cast<int64_t>(godot::Time::get_singleton()->get_unix_time_from_system());
	const godot::String filename = safe_prefix + godot::String("_") + godot::String::num_int64(stamp) + get_recommended_hip_extension();
	return temp_dir.path_join(filename);
}

godot::String HEGoSessionSync::find_houdini_executable() const
{
	godot::String base_path;
	if (HEGoAPI *api = HEGoAPI::get_singleton())
	{
		base_path = api->get_houdini_installation_path();
	}
	if (base_path.is_empty())
	{
		if (godot::OS *os = godot::OS::get_singleton())
		{
			base_path = os->get_environment("HFS");
		}
	}
	if (base_path.is_empty())
	{
		return godot::String();
	}

	const godot::String bin_dir = base_path.path_join("bin");
#ifdef _WIN32
	const char *candidates[] = {"houdinifx.exe", "houdini.exe", "hindie.exe", "hcore.exe"};
#else
	const char *candidates[] = {"houdinifx", "houdini", "hindie", "hcore"};
#endif
	for (const char *exe : candidates)
	{
		const godot::String candidate = bin_dir.path_join(exe);
		if (godot::FileAccess::file_exists(candidate))
		{
			return candidate;
		}
	}
	return godot::String();
}

godot::PackedStringArray HEGoSessionSync::build_session_sync_args(int session_type, godot::String connection_data) const
{
	godot::PackedStringArray args;
	godot::String clean_data = connection_data.strip_edges();

	if (session_type == HEGoAPI::SESSION_NAMED_PIPE)
	{
		if (clean_data.is_empty())
		{
			clean_data = DEFAULT_NAMED_PIPE;
		}
		args.append(godot::String("-hess=pipe:") + clean_data);
	}
	else if (session_type == HEGoAPI::SESSION_TCP_SOCKET)
	{
		if (clean_data.is_empty())
		{
			clean_data = godot::String::num_int64(DEFAULT_TCP_PORT);
		}
		args.append(godot::String("-hess=port:") + clean_data);
	}
	else if (session_type == HEGoAPI::SESSION_IN_PROCESS)
	{
		if (clean_data.is_empty())
		{
			clean_data = DEFAULT_NAMED_PIPE;
		}
		int64_t buf_mb = 500;
		bool ring = true;
		if (HEGoAPI *api = HEGoAPI::get_singleton())
		{
			if (HEGoSessionManager *mgr = api->get_session_manager())
			{
				buf_mb = mgr->get_shared_memory_buffer_size_mb();
				ring = mgr->is_shared_memory_ring_buffer();
			}
		}
		const godot::String buf_type = ring ? godot::String("ring") : godot::String("fixed");
		args.append(godot::String("-hess=shared:") + buf_type + godot::String(":") + godot::String::num_int64(buf_mb) + godot::String(":") + clean_data);
	}

#ifndef _WIN32
	args.append("-foreground");
#endif
	return args;
}

void HEGoSessionSync::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("save_hip_file", "file_path", "lock_nodes"), &HEGoSessionSync::save_hip_file, DEFVAL(false));
	godot::ClassDB::bind_method(godot::D_METHOD("load_hip_file", "file_path", "cook_on_load"), &HEGoSessionSync::load_hip_file, DEFVAL(true));
	godot::ClassDB::bind_method(godot::D_METHOD("set_session_sync_enabled", "enabled"), &HEGoSessionSync::set_session_sync_enabled);
	godot::ClassDB::bind_method(godot::D_METHOD("get_session_sync_info"), &HEGoSessionSync::get_session_sync_info);
	godot::ClassDB::bind_method(
			godot::D_METHOD("set_session_sync_info", "cook_using_houdini_time", "sync_viewport"), &HEGoSessionSync::set_session_sync_info);
	godot::ClassDB::bind_method(godot::D_METHOD("get_time"), &HEGoSessionSync::get_time);
	godot::ClassDB::bind_method(godot::D_METHOD("set_time", "time_seconds"), &HEGoSessionSync::set_time);
	godot::ClassDB::bind_method(
			godot::D_METHOD("configure_shared_memory", "buffer_size_mb", "use_ring_buffer"), &HEGoSessionSync::configure_shared_memory);
	godot::ClassDB::bind_method(godot::D_METHOD("get_session_status"), &HEGoSessionSync::get_session_status);
	godot::ClassDB::bind_method(godot::D_METHOD("get_recommended_hip_extension"), &HEGoSessionSync::get_recommended_hip_extension);
	godot::ClassDB::bind_method(godot::D_METHOD("get_temp_hip_path", "prefix"), &HEGoSessionSync::get_temp_hip_path, DEFVAL("hego_debug"));
	godot::ClassDB::bind_method(godot::D_METHOD("find_houdini_executable"), &HEGoSessionSync::find_houdini_executable);
	godot::ClassDB::bind_method(
			godot::D_METHOD("build_session_sync_args", "session_type", "connection_data"), &HEGoSessionSync::build_session_sync_args, DEFVAL("hapi"));
}

} // namespace HEGo
