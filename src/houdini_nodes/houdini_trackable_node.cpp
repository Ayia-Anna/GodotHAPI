#include "houdini_nodes/houdini_trackable_node.h"

#include "houdini_engine.h"
#include "houdini_session_manager.h"

namespace GodotHAPI
{
void HoudiniTrackableNode::_bind_methods() {}

HoudiniTrackableNode::~HoudiniTrackableNode()
{
	// The session manager tracks nodes with raw pointers, deliberately, so that it does
	// not keep every node GodotHAPI ever created alive. Removing ourselves here is what makes
	// that safe: without it, stopping a session walks the registry resetting node ids
	// through pointers whose objects are long gone.
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	if (api == nullptr)
	{
		return;
	}

	HoudiniSessionManager *session_mgr = api->get_session_manager();
	if (session_mgr != nullptr)
	{
		session_mgr->unregister_node(this);
	}
}
} // namespace GodotHAPI
