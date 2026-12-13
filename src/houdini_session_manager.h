#ifndef GODOT_HAPI_SESSION_MANAGER_H
#define GODOT_HAPI_SESSION_MANAGER_H

#include "hapi/houdini_api.h"
#include "houdini_nodes/houdini_trackable_node.h"
#include <mutex>
#include <string>

#define DEFAULT_NAMED_PIPE "hapi"
#define DEFAULT_HOST_NAME "127.0.0.1"
#define DEFAULT_TCP_PORT 9090

#define RETURN_IF_VALID_NODE_ID(node_id, session)                                                                                                              \
	if (node_id != -1 && session != nullptr)                                                                                                                   \
	{                                                                                                                                                          \
		HAPI_NodeInfo node_info;                                                                                                                               \
		HAPI_Result result = HoudiniApi::GetNodeInfo(session, node_id, &node_info);                                                                            \
		if (result == HAPI_RESULT_SUCCESS && node_info.id == node_id)                                                                                          \
		{                                                                                                                                                      \
			return node_id;                                                                                                                                    \
		}                                                                                                                                                      \
	}

class HoudiniSessionManager
{
public:
	// How GodotHAPI connects to Houdini Engine. NewNamedPipe first tries to attach,
	// then starts a server if needed. Other New* types start the server.
	// The Existing* enum values are reserved and not exposed to GDScript.
	//
	// InProcess starts a shared memory server, which behaves like an in-process
	// session (Houdini starts with GodotHAPI and closes with it) without being HAPI's
	// in-process session type.
	enum SessionType
	{
		InProcess = 1,
		NewNamedPipe = 2,
		NewTCPSocket = 3,
		ExistingNamedPipe = 4,
		ExistingTCPSocket = 5,
		ExistingSharedMemory = 6
	};

	// Whether a value coming from GDScript names a session type GodotHAPI can start.
	static bool is_supported_session_type(int session_type)
	{
		return session_type == InProcess || session_type == NewNamedPipe || session_type == NewTCPSocket;
	}

	HoudiniSessionManager();

	// Connects to a session, starting a server if needed for named pipes.
	// connection_data is the pipe or shared memory name, or
	// the port number for TCP sessions.
	bool start_session(SessionType session_type = NewNamedPipe, const std::string &connection_data = DEFAULT_NAMED_PIPE);

	// Stop the existing session if valid, and creates a new session of the given
	// type, reusing the pipe name or port of the session that was stopped.
	bool restart_session(SessionType session_type, bool use_cooking_thread);

	// Disconnects from borrowed servers; cleans up servers started by GodotHAPI.
	bool stop_session();

	// Initializes the HAPI session, should be called after successfully creating a session
	bool initialize(bool use_cooking_thread);

	// Blocks until the session finishes cooking, polling HAPI for the cook state.
	// Pass a node id to have that node's cook errors and warnings logged.
	bool wait_for_cook(HAPI_NodeId node_id = -1);

	// Blocks until the session is idle, without logging any cook result.
	bool wait_for_ready();

	// Get the HAPI session
	HAPI_Session *get_session();

	// Check if session is currently active
	bool is_session_active();

	// Get the cook options used to initialize the HAPI session
	HAPI_CookOptions *get_cook_options();

	// Shared memory transfer configuration (applied when starting a Shared Memory session).
	void set_shared_memory_options(int64_t buffer_size_mb, bool use_ring_buffer);
	int64_t get_shared_memory_buffer_size_mb() const { return my_shm_buffer_size_mb; }
	bool is_shared_memory_ring_buffer() const { return my_shm_use_ring_buffer; }

	// Session state inspection (used by HoudiniSessionSync / editor diagnostics).
	SessionType get_session_type() const { return my_session_type; }
	std::string get_connection_data() const;
	bool owns_server() const { return my_owns_server; }

	void register_node(GodotHAPI::HoudiniTrackableNode *node);
	void unregister_node(GodotHAPI::HoudiniTrackableNode *node);

private:
	void *libHAPIL;

	HAPI_Session my_session;
	HAPI_CookOptions my_cook_options;
	SessionType my_session_type = InProcess;
	// Only a server we started may be cleaned up or shut down on disconnect.
	bool my_owns_server = false;
	std::string my_named_pipe = DEFAULT_NAMED_PIPE;
	int my_tcp_port = DEFAULT_TCP_PORT;
	std::string my_shared_memory_name;
	int64_t my_shm_buffer_size_mb = 500;
	bool my_shm_use_ring_buffer = true;

	// Every node instantiated in the session, so their ids can be reset when it ends.
	//
	// Deliberately non-owning: holding a reference would keep every node GodotHAPI ever
	// created alive for the lifetime of the plugin. Each node removes itself in
	// ~HoudiniTrackableNode instead, which is what keeps these pointers valid.
	//
	// Guarded because register_node runs on the task scheduler's worker thread while
	// stop_session iterates from the main thread.
	std::vector<GodotHAPI::HoudiniTrackableNode *> nodes;
	std::mutex nodes_mutex;
};

#endif // GODOT_HAPI_SESSION_MANAGER_H