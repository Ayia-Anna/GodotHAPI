#ifndef TRANSFORM_H
#define TRANSFORM_H

#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"
#include "util/houdini_util.h"

#include <godot_cpp/core/class_db.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
void set_object_transform(HoudiniSessionManager *session_mgr, const HAPI_NodeId node_id, const godot::Transform3D &transform);
HAPI_TransformEuler godot_to_houdini_transform(const godot::Transform3D &transform);

} // namespace Geo
} // namespace Util
} // namespace GodotHAPI

#endif // TRANSFORM_H
