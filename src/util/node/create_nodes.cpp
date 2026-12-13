#include "util/node/create_nodes.h"
#include "util/geo/geo_cache.h"
#include "util/houdini_util.h"

#include <godot_cpp/classes/project_settings.hpp>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Node
{

godot::String resolve_godot_path(const godot::String &path)
{
	if (path.is_empty())
	{
		return path;
	}

	if (path.begins_with("res://") || path.begins_with("user://"))
	{
		godot::ProjectSettings *ps = godot::ProjectSettings::get_singleton();
		if (ps != nullptr)
		{
			return ps->globalize_path(path);
		}
	}

	return path;
}

bool load_asset_library(HoudiniSessionManager *session_mgr, const godot::String &resolved_path, const godot::PackedByteArray &memory_buffer,
		bool allow_overwrite, HAPI_AssetLibraryId &out_library_id, godot::PackedStringArray &out_asset_names, godot::String &out_error)
{
	out_library_id = -1;
	out_asset_names.clear();
	out_error = "";

	if (session_mgr == nullptr || !session_mgr->is_session_active())
	{
		out_error = "Houdini Engine session is not active.";
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
		return false;
	}

	HAPI_Session *session = session_mgr->get_session();
	HAPI_Result res = HAPI_RESULT_FAILURE;

	if (memory_buffer.size() > 0)
	{
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE,
				"Loading HDA library from memory (" + godot::String::num_int64(memory_buffer.size()) + " bytes): " + resolved_path);
		res = HoudiniApi::LoadAssetLibraryFromMemory(session, reinterpret_cast<const char *>(memory_buffer.ptr()),
				static_cast<int>(memory_buffer.size()), allow_overwrite ? 1 : 0, &out_library_id);
	}
	else
	{
		if (resolved_path.is_empty())
		{
			out_error = "HDA file path is empty.";
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
			return false;
		}

		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Loading HDA library from file: " + resolved_path);
		godot::CharString path_utf8 = resolved_path.utf8();
		res = HoudiniApi::LoadAssetLibraryFromFile(session, path_utf8.get_data(), allow_overwrite ? 1 : 0, &out_library_id);
	}

	if (res != HAPI_RESULT_SUCCESS || out_library_id < 0)
	{
		std::string hapi_err = GodotHAPI::Util::Hapi::get_last_error(session);
		out_error = "Failed to load HDA library '" + resolved_path + "'" + (hapi_err.empty() ? "" : (": " + godot::String(hapi_err.c_str())));
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
		return false;
	}

	int asset_count = 0;
	res = HoudiniApi::GetAvailableAssetCount(session, out_library_id, &asset_count);
	if (res != HAPI_RESULT_SUCCESS || asset_count <= 0)
	{
		std::string hapi_err = GodotHAPI::Util::Hapi::get_last_error(session);
		out_error = "HDA library '" + resolved_path + "' has no available assets" + (hapi_err.empty() ? "" : (": " + godot::String(hapi_err.c_str())));
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
		return false;
	}

	std::vector<HAPI_StringHandle> handles(asset_count);
	res = HoudiniApi::GetAvailableAssets(session, out_library_id, handles.data(), asset_count);
	if (res != HAPI_RESULT_SUCCESS)
	{
		std::string hapi_err = GodotHAPI::Util::Hapi::get_last_error(session);
		out_error = "Failed to read asset names from HDA library '" + resolved_path + "'" + (hapi_err.empty() ? "" : (": " + godot::String(hapi_err.c_str())));
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
		return false;
	}

	const godot::PackedStringArray resolved_names = GodotHAPI::Util::Hapi::get_strings_batch_packed(session, handles.data(), asset_count);
	for (int i = 0; i < resolved_names.size(); ++i)
	{
		if (!resolved_names[i].is_empty())
		{
			out_asset_names.append(resolved_names[i]);
		}
	}

	if (out_asset_names.is_empty())
	{
		out_error = "HDA library '" + resolved_path + "' returned empty asset names.";
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, out_error);
		return false;
	}

	GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::NODE,
			"Loaded HDA library '" + resolved_path + "' (" + godot::String::num_int64(out_asset_names.size()) + " asset(s))");
	return true;
}

// Load a new HDA asset
bool load_asset(HoudiniSessionManager *session_mgr, const char *otl_path, HAPI_AssetLibraryId &asset_library_id, std::string &asset_name)
{
	if (otl_path == nullptr || otl_path[0] == '\0')
	{
		return false;
	}

	godot::PackedStringArray asset_names;
	godot::String error_msg;
	if (!load_asset_library(session_mgr, godot::String::utf8(otl_path), godot::PackedByteArray(), true, asset_library_id, asset_names, error_msg))
	{
		return false;
	}

	godot::CharString first_utf8 = asset_names[0].utf8();
	asset_name = std::string(first_utf8.get_data(), first_utf8.length());
	return true;
}

// Query and list the parameters of the given node
bool get_parms(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	// Kept for header compatibility; parameter retrieval lives in util/parm/get_parms.cpp
	return session_mgr != nullptr && node_id >= 0;
}

// Query and list the point, vertex, prim and detail attributes of the given node
bool get_attribs(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_PartId part_id)
{
	// Kept for header compatibility; attribute retrieval lives in util/attrib/fetch_attribs.cpp
	return session_mgr != nullptr && node_id >= 0 && part_id >= 0;
}

HAPI_NodeId instantiate_hda_from_name(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id)
{
	GodotHAPI::Util::Log::line();

	godot::CharString utf8 = name.utf8();
	std::string asset_name(utf8.get_data(), utf8.length());

	node_id = instantiate_hda(session_mgr, &asset_name, node_id);

	if (node_id < 0)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Couldn't instantiate asset. Make sure your name is correct, e.g. Sop/houdini_example_hda");
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Check https://www.sidefx.com/docs/hengine/group___nodes.html#ga805b9d498cfd0b8709b1a05f59a538a6 for "
							   "reference");
	}

	return node_id;
}

HAPI_NodeId instantiate_hda_from_path(HoudiniSessionManager *session_mgr, const godot::String &path, HAPI_NodeId node_id)
{
	GodotHAPI::Util::Log::line();
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Loading asset from path: " + path);

	godot::CharString otl_utf8 = path.utf8();
	HAPI_AssetLibraryId asset_id = -1;
	std::string asset_name;

	if (!load_asset(session_mgr, otl_utf8.get_data(), asset_id, asset_name))
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Can't load asset from path: " + path);
		return -1;
	}

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Loaded asset: " + godot::String::utf8(asset_name.c_str()));
	return instantiate_hda(session_mgr, &asset_name, node_id);
}

HAPI_NodeId instantiate_hda(HoudiniSessionManager *session_mgr, const std::string *asset_name, HAPI_NodeId node_id)
{
	RETURN_IF_VALID_NODE_ID(node_id, session_mgr->get_session());
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Instantiating op: " + godot::String(asset_name->c_str()));
	return create_and_cook_node(session_mgr, asset_name->c_str(), node_id);
}

HAPI_NodeId create_and_cook_node(HoudiniSessionManager *session_mgr, const char *operator_name, HAPI_NodeId node_id)
{
	RETURN_IF_VALID_NODE_ID(node_id, session_mgr->get_session());
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Creating and cooking node: " + godot::String(operator_name) + "...");

	// Use HOUDINI_CHECK_ERROR_RETURN to gracefully handle license failures and return invalid node
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::CreateNode(session_mgr->get_session(), -1, operator_name, "", false, &node_id), -1);
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::CookNode(session_mgr->get_session(), node_id, session_mgr->get_cook_options()), -1);

	session_mgr->wait_for_ready();
	return node_id;
}

HAPI_NodeId create_and_cook_input_node(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id)
{
	RETURN_IF_VALID_NODE_ID(node_id, session_mgr->get_session());
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Creating input node");

	HOUDINI_CHECK_ERROR(HoudiniApi::CreateInputNode(session_mgr->get_session(), -1, &node_id, name.utf8()));
	HOUDINI_CHECK_ERROR(HoudiniApi::CookNode(session_mgr->get_session(), node_id, session_mgr->get_cook_options()));
	session_mgr->wait_for_ready();
	return node_id;
}

HAPI_NodeId create_and_cook_input_curve_node(HoudiniSessionManager *session_mgr, const godot::String &name, HAPI_NodeId node_id)
{
	RETURN_IF_VALID_NODE_ID(node_id, session_mgr->get_session());
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Creating input curve node");
	HOUDINI_CHECK_ERROR(HoudiniApi::CreateInputCurveNode(session_mgr->get_session(), -1, &node_id, name.utf8()));
	session_mgr->wait_for_ready();
	return node_id;
}

HAPI_NodeId instantiate_geo_file(HoudiniSessionManager *session_mgr, const godot::String &resolved_path, HAPI_NodeId node_id)
{
	if (session_mgr == nullptr || !session_mgr->is_session_active())
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Cannot load geometry file: Houdini session is not active.");
		return -1;
	}
	if (resolved_path.is_empty())
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Cannot load geometry file: path is empty.");
		return -1;
	}

	HAPI_Session *session = session_mgr->get_session();
	bool reusing_existing = false;
	if (node_id >= 0)
	{
		HAPI_NodeInfo info{};
		if (HoudiniApi::GetNodeInfo(session, node_id, &info) == HAPI_RESULT_SUCCESS && info.id >= 0)
		{
			reusing_existing = true;
		}
		else
		{
			node_id = -1;
		}
	}

	if (!reusing_existing)
	{
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Creating Sop/file node for geometry file: " + resolved_path);
		HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::CreateNode(session, -1, "Sop/file", "houdini_geo_file", false, &node_id), -1);
	}

	HAPI_ParmId file_parm_id = -1;
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::GetParmIdFromName(session, node_id, "file", &file_parm_id), -1);
	godot::CharString path_utf8 = resolved_path.utf8();
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::SetParmStringValue(session, node_id, path_utf8.get_data(), file_parm_id, 0), -1);

	if (reusing_existing)
	{
		HAPI_ParmId reload_parm_id = -1;
		if (HoudiniApi::GetParmIdFromName(session, node_id, "reload", &reload_parm_id) == HAPI_RESULT_SUCCESS)
		{
			HoudiniApi::SetParmIntValue(session, node_id, "reload", 0, 1);
		}
	}

	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::CookNode(session, node_id, session_mgr->get_cook_options()), -1);
	if (!session_mgr->wait_for_cook(node_id))
	{
		return -1;
	}

	GodotHAPI::Util::Geo::GeoCache::invalidate(node_id);
	return node_id;
}

bool delete_node(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	if (node_id < 0)
	{
		return false;
	}

	GodotHAPI::Util::Geo::GeoCache::invalidate(node_id);

	if (session_mgr == nullptr || !session_mgr->is_session_active())
	{
		return false;
	}

	HAPI_Session *session = session_mgr->get_session();
	HAPI_NodeInfo info{};
	if (HoudiniApi::GetNodeInfo(session, node_id, &info) != HAPI_RESULT_SUCCESS)
	{
		return false;
	}

	HAPI_NodeId target_id = node_id;
	// SOPs created with parent -1 are wrapped in an auto-generated OBJ/geo container.
	// Delete that wrapper only if it contains no other child nodes.
	if (info.type == HAPI_NODETYPE_SOP && info.parentId >= 0)
	{
		HAPI_NodeInfo parent_info{};
		if (HoudiniApi::GetNodeInfo(session, info.parentId, &parent_info) == HAPI_RESULT_SUCCESS &&
				parent_info.type == HAPI_NODETYPE_OBJ && parent_info.parentId >= 0)
		{
			int child_count = 0;
			if (HoudiniApi::ComposeChildNodeList(session, info.parentId, HAPI_NODETYPE_ANY, HAPI_NODEFLAGS_ANY, false, &child_count) == HAPI_RESULT_SUCCESS &&
					child_count <= 1)
			{
				target_id = info.parentId;
			}
		}
	}

	HAPI_Result res = HoudiniApi::DeleteNode(session, target_id);
	if (res != HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::NODE,
				"Failed to delete Houdini node " + godot::String::num_int64(target_id) + ": " + GodotHAPI::Util::Hapi::get_last_error(session).c_str());
		return false;
	}

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Deleted Houdini node " + godot::String::num_int64(target_id));
	return true;
}

} // namespace Node
} // namespace Util
} // namespace GodotHAPI
