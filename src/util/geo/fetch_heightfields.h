#ifndef GODOT_HAPI_FETCH_HEIGHTFIELDS_H
#define GODOT_HAPI_FETCH_HEIGHTFIELDS_H

#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::Array get_heightfield_layers(
		HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::PackedStringArray &read_prim_attribs, bool auto_cook = true);
godot::Ref<godot::Image> fetch_heightfield_layer_image(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, int part_id, bool auto_cook = true);
} // namespace Geo
} // namespace Util
} // namespace GodotHAPI

#endif // GODOT_HAPI_FETCH_HEIGHTFIELDS_H