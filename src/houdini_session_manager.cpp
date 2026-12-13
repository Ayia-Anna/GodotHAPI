#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include <godot_cpp/variant/utility_functions.hpp>

#include "hapi/houdini_platform.h"
#include "util/geo/geo_cache.h"

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <thread>
#include <vector>

namespace
{
// Adaptive cook polling: fast cooks finish in <0.5ms without waiting a full 2ms slice,
// while long cooks back off to 2ms so the worker thread never burns CPU.
constexpr int COOK_POLL_MIN_US = 250;
constexpr int COOK_POLL_MAX_US = 2000;

bool poll_again(int status, HAPI_Result result, int &sleep_us)
{
	if (status <= HAPI_STATE_MAX_READY_STATE || result != HAPI_RESULT_SUCCESS)
	{
		return false;
	}

	std::this_thread::sleep_for(std::chrono::microseconds(sleep_us));
	if (sleep_us < COOK_POLL_MAX_US)
	{
		sleep_us = std::min(sleep_us * 2, COOK_POLL_MAX_US);
	}
	return true;
}
} // namespace

HoudiniSessionManager::HoudiniSessionManager() : libHAPIL(nullptr), my_session{}, my_cook_options{} {}

bool HoudiniSessionManager::start_session(SessionType session_type, const std::string &connection_data)
{
	// Load the HAPI library
	libHAPIL = HoudiniPlatform::initialize_hapi();

	// Parse connection data based on session type
	std::string named_pipe = connection_data;
	int tcp_port = DEFAULT_TCP_PORT;

	// For TCP sessions the connection data is the port number. It comes from
	// GDScript, so it is not necessarily a number at all, and the extension is built
	// without exceptions - std::stoi would terminate the process rather than throw.
	if (session_type == NewTCPSocket || session_type == ExistingTCPSocket)
	{
		char *parse_end = nullptr;
		const long parsed_port = std::strtol(connection_data.c_str(), &parse_end, 10);
		const bool is_port = parse_end != connection_data.c_str() && *parse_end == '\0' && parsed_port > 0 && parsed_port <= 65535;
		if (is_port)
		{
			tcp_port = static_cast<int>(parsed_port);
		}
		else
		{
			GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::SESSION, godot::String("Connection data '") + connection_data.c_str() + "' is not a valid port number, using " +
					godot::String::num_int64(DEFAULT_TCP_PORT) + ".");
		}
	}

	// Only start a new Session if we dont already have a valid one
	if (HAPI_RESULT_SUCCESS == HoudiniApi::IsSessionValid(&my_session))
		return true;

	// Clear the connection error before starting a new session
	HoudiniApi::ClearConnectionError();

	// Init the thrift server options (including Shared Memory transfer settings).
	HAPI_ThriftServerOptions server_options = HoudiniApi::ThriftServerOptions_Create();
	server_options.autoClose = true;
	server_options.timeoutMs = 3000.0f;
	server_options.sharedMemoryBufferSize = my_shm_buffer_size_mb;
	server_options.sharedMemoryBufferType =
			my_shm_use_ring_buffer ? HAPI_THRIFT_SHARED_MEMORY_RING_BUFFER : HAPI_THRIFT_SHARED_MEMORY_FIXED_LENGTH_BUFFER;

	my_session_type = session_type;
	my_owns_server = false;
	my_named_pipe = named_pipe;
	my_tcp_port = tcp_port;
	my_shared_memory_name = named_pipe;
	HAPI_Result session_result = HAPI_RESULT_FAILURE;
	if (session_type == SessionType::NewNamedPipe)
	{
		// Session Sync may already be listening on this pipe. Connecting first
		// avoids spawning a competing server and leaves its scene owned by Houdini.
		HAPI_SessionInfo session_info = HoudiniApi::SessionInfo_Create();
		session_result = HoudiniApi::CreateThriftNamedPipeSession(&my_session, my_named_pipe.c_str(), &session_info);
		if (session_result == HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Attached to the existing named-pipe server.");
		}
		else
		{
			HoudiniApi::ClearConnectionError();
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Starting a named-pipe server...");
			HAPI_ProcessId process_id;
			HAPI_Result server_result;
			HOUDINI_CHECK_ERROR_GET(&server_result, HoudiniApi::StartThriftNamedPipeServer(&server_options, my_named_pipe.c_str(), &process_id, nullptr));
			my_owns_server = server_result == HAPI_RESULT_SUCCESS;

			// Another process can win the race to start the server. In that case
			// a successful connection below is borrowed too, so never clean it up.
			session_result = HoudiniApi::CreateThriftNamedPipeSession(&my_session, my_named_pipe.c_str(), &session_info);
		}
	}
	else if (session_type == SessionType::NewTCPSocket)
	{
		// Attach to an existing TCP Session Sync if one is already listening on this port.
		HAPI_SessionInfo session_info = HoudiniApi::SessionInfo_Create();
		session_result = HoudiniApi::CreateThriftSocketSession(&my_session, DEFAULT_HOST_NAME, my_tcp_port, &session_info);
		if (session_result == HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Attached to the existing TCP socket server.");
		}
		else
		{
			HoudiniApi::ClearConnectionError();
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Starting a TCP socket server...");
			HAPI_ProcessId process_id;
			HAPI_Result server_result;
			HOUDINI_CHECK_ERROR_GET(&server_result, HoudiniApi::StartThriftSocketServer(&server_options, my_tcp_port, &process_id, nullptr));
			my_owns_server = server_result == HAPI_RESULT_SUCCESS;

			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Connecting to the TCP socket session...");
			session_result = HoudiniApi::CreateThriftSocketSession(&my_session, DEFAULT_HOST_NAME, my_tcp_port, &session_info);
		}
	}
	else if (session_type == SessionType::InProcess)
	{
		// InProcess uses a Thrift Shared Memory server. HAPI_SessionInfo buffer size and
		// type must match HAPI_ThriftServerOptions passed to StartThriftSharedMemoryServer.
		HAPI_SessionInfo session_info = HoudiniApi::SessionInfo_Create();
		session_info.sharedMemoryBufferSize = my_shm_buffer_size_mb;
		session_info.sharedMemoryBufferType = server_options.sharedMemoryBufferType;
		session_info.enableSharedMemoryDataTransfer = true;
		session_result = HoudiniApi::CreateThriftSharedMemorySession(&my_session, my_shared_memory_name.c_str(), &session_info);
		if (session_result == HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Attached to the existing Shared Memory server.");
		}
		else
		{
			HoudiniApi::ClearConnectionError();
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Starting a Shared Memory server...");
			HAPI_ProcessId process_id;
			HAPI_Result server_result;
			HOUDINI_CHECK_ERROR_GET(&server_result, HoudiniApi::StartThriftSharedMemoryServer(&server_options, my_shared_memory_name.c_str(), &process_id, nullptr));
			my_owns_server = server_result == HAPI_RESULT_SUCCESS;
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Connecting to shared memory session...");
			session_result = HoudiniApi::CreateThriftSharedMemorySession(&my_session, my_shared_memory_name.c_str(), &session_info);
		}
	}
	else
	{
		// The Existing* types are declared but not implemented yet.
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, godot::String("Unsupported session type ") + godot::String::num_int64(session_type) + ".");
	}

	if (session_result != HAPI_RESULT_SUCCESS)
	{
		if (session_type != SessionType::InProcess)
		{
			std::string connectionError = GodotHAPI::Util::Hapi::get_connection_error();
			if (!connectionError.empty())
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Houdini Engine Session failed to connect - " + godot::String(connectionError.c_str()));
		}

		return false;
	}

	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Started Session.");

	bool use_cooking_thread = true; // Enables asynchronous cooking of nodes.

	if (!initialize(use_cooking_thread))
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Failed to initialize HAPI.");
		HoudiniApi::CloseSession(&my_session);
		my_session = {};
		my_owns_server = false;
		return false;
	}

	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Initialized HAPI");

	return true;
}

bool HoudiniSessionManager::stop_session()
{
	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Cleaning up and closing session...");

	if (HAPI_RESULT_SUCCESS == HoudiniApi::IsSessionValid(&my_session))
	{
		// Cleanup resets the entire scene, including nodes made in the Houdini UI.
		// A borrowed server only needs its client connection closed.
		if (my_owns_server)
			HoudiniApi::Cleanup(&my_session);

		// When using an in-process session, this method must be called
		// in order for the host process to shutdown cleanly.
		if (my_owns_server && my_session_type == InProcess)
			HoudiniApi::Shutdown(&my_session);

		HoudiniApi::CloseSession(&my_session);
	}

	my_session = {};
	my_owns_server = false;
	HoudiniApi::finalize_hapi();
	HoudiniPlatform::free_lib_hapil(libHAPIL);
	libHAPIL = nullptr;

	// Node ids are only meaningful inside a session, so cached geometry cannot
	// outlive it.
	GodotHAPI::Util::Geo::GeoCache::invalidate_all();

	// Reset node_id for all tracked nodes while holding nodes_mutex.
	// reset_node_id() only resets local scalar state and never re-acquires nodes_mutex,
	// so holding the lock avoids a use-after-free if another thread destroys a node concurrently.
	size_t reset_count = 0;
	{
		std::lock_guard<std::mutex> lock(nodes_mutex);
		reset_count = nodes.size();
		for (GodotHAPI::HoudiniTrackableNode *node : nodes)
		{
			if (node != nullptr)
			{
				node->reset_node_id();
			}
		}
	}

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Reset " + godot::String::num_int64(reset_count) + " node ids");

	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Closed Session, finalized hapi and freed libHAPIL.");
	return true;
}

bool HoudiniSessionManager::restart_session(SessionType session_type, bool use_cooking_thread)
{
	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Restarting the Houdini Engine session...");

	// Make sure we stop the current session if it is still valid
	stop_session();

	// Reuse the connection data of the session we just stopped, so a restart lands
	// on the same pipe or port.
	const std::string connection_data =
			(session_type == NewTCPSocket || session_type == ExistingTCPSocket) ? std::to_string(my_tcp_port) : my_named_pipe;

	if (!start_session(session_type, connection_data))
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Failed to restart the Houdini Engine session - Failed to start the new Session");
		return false;
	}

	(void)use_cooking_thread;
	return true;
}

bool HoudiniSessionManager::initialize(bool use_cooking_thread)
{
	// We need a Valid Session
	if (HAPI_RESULT_SUCCESS != HoudiniApi::IsSessionValid(get_session()))
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Failed to initialize HAPI: The session is invalid.");
		return false;
	}

	// The same cook policy applies even when HAPI is already initialized.
	my_cook_options = HoudiniApi::CookOptions_Create();

	my_cook_options.curveRefineLOD = 8.0f;
	my_cook_options.clearErrorsAndWarnings = false;
	my_cook_options.maxVerticesPerPrimitive = 3;
	my_cook_options.splitGeosByGroup = false;
	my_cook_options.refineCurveToLinear = false;
	my_cook_options.handleBoxPartTypes = false;
	my_cook_options.handleSpherePartTypes = false;
	my_cook_options.splitPointsByVertexAttributes = false;
	my_cook_options.packedPrimInstancingMode = HAPI_PACKEDPRIM_INSTANCING_MODE_FLAT;

	if (HoudiniApi::IsInitialized(get_session()) == HAPI_RESULT_NOT_INITIALIZED)
	{
		HAPI_Result result = HoudiniApi::Initialize(get_session(), // session
				&my_cook_options,
				use_cooking_thread, // use_cooking_thread
				-1, // cooking_thread_stack_size
				"", // houdini_environment_files
				nullptr, // otl_search_path
				nullptr, // dso_search_path
				nullptr, // image_dso_search_path
				nullptr // audio_dso_search_path
		);

		if (result == HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Successfully initialized Houdini Engine.");
		}
		else if (result == HAPI_RESULT_ALREADY_INITIALIZED)
		{
			// Reused session? just notify the user
			GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Successfully initialized Houdini Engine - HAPI was already initialized.");
		}
		else
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Houdini Engine API initialization failed");
			return false;
		}
	}

	return true;
}

HAPI_Session *HoudiniSessionManager::get_session() { return &my_session; }

bool HoudiniSessionManager::is_session_active() { return HAPI_RESULT_SUCCESS == HoudiniApi::IsSessionValid(&my_session); }

HAPI_CookOptions *HoudiniSessionManager::get_cook_options() { return &my_cook_options; }

void HoudiniSessionManager::register_node(GodotHAPI::HoudiniTrackableNode *node)
{
	if (node == nullptr)
	{
		return;
	}

	std::lock_guard<std::mutex> lock(nodes_mutex);

	// Instantiating a node that already exists re-registers it, so skip duplicates.
	for (unsigned int i = 0; i < nodes.size(); i++)
	{
		if (nodes[i] == node)
		{
			return;
		}
	}

	nodes.push_back(node);
}

void HoudiniSessionManager::unregister_node(GodotHAPI::HoudiniTrackableNode *node)
{
	std::lock_guard<std::mutex> lock(nodes_mutex);
	nodes.erase(std::remove(nodes.begin(), nodes.end(), node), nodes.end());
}

bool HoudiniSessionManager::wait_for_cook(HAPI_NodeId node_id)
{
	if (!get_session())
		return false;

	int status = HAPI_STATE_MAX;
	HAPI_Result result;
	int sleep_us = COOK_POLL_MIN_US;
	do
	{
		result = HoudiniApi::GetStatus(get_session(), HAPI_STATUS_COOK_STATE, &status);
	} while (poll_again(status, result, sleep_us));

	if (node_id != -1)
	{
		const std::string cook_result = GodotHAPI::Util::Hapi::get_composed_cook_result(get_session(), node_id);
		if (!cook_result.empty())
		{
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, godot::String(cook_result.c_str()));
		}
	}

	// Three outcomes are possible here and they are not the same thing.
	//
	// A bad HAPI result, or a cook that ended with fatal errors, means there is no usable
	// geometry: the caller must not carry on. An HDA that ends in READY_WITH_COOK_ERRORS
	// reported errors but still produced geometry, which is common and often deliberate,
	// so that is a warning and not a failure - treating it as one would stop output for
	// assets that work today.
	if (result != HAPI_RESULT_SUCCESS || status == HAPI_STATE_READY_WITH_FATAL_ERRORS)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::SESSION, "Cook failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_cook_error(get_session()).c_str()));
		return false;
	}

	GodotHAPI::Util::Log::line();
	if (status != HAPI_STATE_READY)
	{
		GodotHAPI::Util::Log::warning(
				GodotHAPI::Util::Log::Category::SESSION, "Cooked with errors: " + godot::String(GodotHAPI::Util::Hapi::get_last_cook_error(get_session()).c_str()));
	}
	else
	{
		GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::SESSION, "Cooking completed!");
	}
	return true;
}

bool HoudiniSessionManager::wait_for_ready()
{
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::SESSION, "Waiting for async call");
	if (!get_session())
	{
		return false;
	}
	int status = HAPI_STATE_MAX;
	HAPI_Result result;
	int sleep_us = COOK_POLL_MIN_US;
	do
	{
		result = HoudiniApi::GetStatus(get_session(), HAPI_STATUS_COOK_STATE, &status);
	} while (poll_again(status, result, sleep_us));

	return true;
}

void HoudiniSessionManager::set_shared_memory_options(int64_t buffer_size_mb, bool use_ring_buffer)
{
	my_shm_buffer_size_mb = std::max<int64_t>(16, buffer_size_mb);
	my_shm_use_ring_buffer = use_ring_buffer;
}

std::string HoudiniSessionManager::get_connection_data() const
{
	if (my_session_type == NewTCPSocket || my_session_type == ExistingTCPSocket)
	{
		return std::to_string(my_tcp_port);
	}
	if (my_session_type == InProcess || my_session_type == ExistingSharedMemory)
	{
		return my_shared_memory_name.empty() ? my_named_pipe : my_shared_memory_name;
	}
	return my_named_pipe;
}