#ifndef SET_PARMS_H
#define SET_PARMS_H

#include "houdini_session_manager.h"
#include <godot_cpp/variant/variant.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Parm
{
void set_parm(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value);
void set_parm_no_wait(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value);
bool revert_parm_to_default(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, int index = -1);
bool revert_all_parms_to_default(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id);
bool set_ramp_parm(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, const godot::Array &stops);
void remove_multiparm_instance(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position);
void insert_multiparm_instance(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position);

} // namespace Parm
} // namespace Util
} // namespace GodotHAPI

#endif // SET_PARMS_H
