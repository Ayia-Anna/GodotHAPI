#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"

#include <godot_cpp/classes/resource.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::Dictionary fetch_points(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::Ref<godot::Resource> fetch_point_config, bool auto_cook = true);
} // namespace Geo
} // namespace Util
} // namespace GodotHAPI