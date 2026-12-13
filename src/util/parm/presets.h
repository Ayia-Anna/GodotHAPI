#ifndef PRESETS_H
#define PRESETS_H

#include "houdini_session_manager.h"
#include <godot_cpp/variant/variant.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Parm
{
godot::PackedByteArray get_preset(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id);
void set_preset(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::PackedByteArray preset);
} // namespace Parm
} // namespace Util
} // namespace GodotHAPI

#endif // GET_PARMS_H