#ifndef CREATE_NODES_H
#define CREATE_NODES_H

#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <string>

namespace GodotHAPI
{
namespace Util
{
namespace Node
{
// Resolve a Godot path (res://, user://, or OS path) to an absolute filesystem path.
// Must be called on the main thread when ProjectSettings is needed.
godot::String resolve_godot_path(const godot::String &path);

// Load an HDA/OTL library from disk (supports single files and Expanded HDA directories)
// or from an in-memory byte buffer (non-locking on Windows).
// Populates out_library_id and out_asset_names on success.
bool load_asset_library(HoudiniSessionManager *session_mgr, const godot::String &resolved_path, const godot::PackedByteArray &memory_buffer,
		bool allow_overwrite, HAPI_AssetLibraryId &out_library_id, godot::PackedStringArray &out_asset_names, godot::String &out_error);

// Load a new HDA asset (convenience wrapper returning the first available asset name).
bool load_asset(HoudiniSessionManager *session_mgr, const char *otl_path, HAPI_AssetLibraryId &asset_library_id, std::string &asset_name);

// Query and list the parameters of the given node
bool get_parms(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id);

// Query and list the point, vertex, prim and detail attributes of the given node
bool get_attribs(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_PartId part_id);

// Instantiate HDA from name
HAPI_NodeId instantiate_hda_from_name(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id);

// Instantiate HDA from path (loads library and instantiates sub_asset_index)
HAPI_NodeId instantiate_hda_from_path(HoudiniSessionManager *session_mgr, const godot::String &path, HAPI_NodeId node_id);

HAPI_NodeId instantiate_hda(HoudiniSessionManager *session_mgr, const std::string *asset_name, HAPI_NodeId node_id);
HAPI_NodeId create_and_cook_node(HoudiniSessionManager *session_mgr, const char *operator_name, HAPI_NodeId node_id);
HAPI_NodeId create_and_cook_input_node(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id);
HAPI_NodeId create_and_cook_input_curve_node(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id);

// Instantiate (or reuse and reload) a Sop/file node pointing at a .bgeo / .bgeo.sc / .geo file.
HAPI_NodeId instantiate_geo_file(HoudiniSessionManager *session_mgr, const godot::String &resolved_path, HAPI_NodeId node_id);

// Delete a node from the active Houdini session (cleans up auto-created OBJ wrapper for SOP nodes).
bool delete_node(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id);

} // namespace Node
} // namespace Util
} // namespace GodotHAPI

#endif // CREATE_NODES_H
