#ifndef GODOT_HAPI_FETCH_CURVES_H
#define GODOT_HAPI_FETCH_CURVES_H

#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::Array fetch_curves(
    HoudiniSessionManager *session_mgr, 
    HAPI_NodeId node_id, 
    const godot::PackedStringArray &read_prim_attribs,
    const godot::PackedStringArray &read_point_attribs,
    bool auto_cook
);
} // namespace Geo
} // namespace Util
} // namespace GodotHAPI

#endif // GODOT_HAPI_FETCH_CURVES_H