#ifndef GET_PARMS_H
#define GET_PARMS_H

#include "houdini_session_manager.h"
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Parm
{
godot::Dictionary get_parm_dict(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id);

} // namespace Parm
} // namespace Util
} // namespace GodotHAPI

#endif // GET_PARMS_H