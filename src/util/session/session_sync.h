#ifndef HEGO_SESSION_SYNC_H
#define HEGO_SESSION_SYNC_H

#include "hego_task.h"

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace HEGo
{

// Dedicated C++ subdomain for P0.3 Debug & Session Sync tools:
// - Save / Load Houdini .hip / .hiplc / .hipnc debug scenes asynchronously
// - Query / toggle HAPI Session Sync state (cookUsingHoudiniTime, syncViewport)
// - Query / set Houdini timeline time
// - Configure Thrift Shared Memory buffer size & ring/fixed mode
// - Locate the Houdini GUI executable and format -hess= Session Sync launch arguments
class HEGoSessionSync : public godot::RefCounted
{
	GDCLASS(HEGoSessionSync, godot::RefCounted)

public:
	HEGoSessionSync() = default;
	~HEGoSessionSync() override = default;

	// Async HAPI operations (serialized on HEGoTaskScheduler worker thread)
	godot::Ref<HEGoTask> save_hip_file(godot::String file_path, bool lock_nodes = false);
	godot::Ref<HEGoTask> load_hip_file(godot::String file_path, bool cook_on_load = true);
	godot::Ref<HEGoTask> set_session_sync_enabled(bool enabled);
	godot::Ref<HEGoTask> get_session_sync_info();
	godot::Ref<HEGoTask> set_session_sync_info(bool cook_using_houdini_time, bool sync_viewport);
	godot::Ref<HEGoTask> get_time();
	godot::Ref<HEGoTask> set_time(double time_seconds);

	// Sync configuration & diagnostics
	void configure_shared_memory(int64_t buffer_size_mb, bool use_ring_buffer);
	godot::Dictionary get_session_status() const;
	godot::String get_recommended_hip_extension() const;
	godot::String get_temp_hip_path(godot::String prefix = "hego_debug") const;
	godot::String find_houdini_executable() const;
	godot::PackedStringArray build_session_sync_args(int session_type, godot::String connection_data = "hapi") const;

	static void _bind_methods();
};

} // namespace HEGo

#endif // HEGO_SESSION_SYNC_H
