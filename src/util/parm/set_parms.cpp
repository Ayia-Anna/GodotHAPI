#include "util/parm/set_parms.h"

#include "hapi/houdini_api.h"
#include "util/houdini_util.h"
#include "util/log/log.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <algorithm>
#include <string>
#include <unordered_map>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Parm
{
namespace
{
// Resolves the tuple sub-index when a caller passes a Houdini channel name such as
// "sizey", "tz", "basecolorb", or "div2" for a multi-component parameter ("size", "t", etc.).
// Without this, HAPI_SetParmFloatValue(..., "sizey", 0, val) resolves to tuple "size" at index 0!
int resolve_tuple_component_index(HAPI_Session *session, HAPI_NodeId node_id, const char *name_utf8, std::string &out_base_name)
{
	out_base_name = name_utf8 ? name_utf8 : "";
	if (session == nullptr || name_utf8 == nullptr || name_utf8[0] == '\0')
	{
		return 0;
	}
	HAPI_ParmId parm_id = -1;
	if (HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id) != HAPI_RESULT_SUCCESS || parm_id < 0)
	{
		return 0;
	}
	HAPI_ParmInfo info;
	if (HoudiniApi::GetParmInfo(session, node_id, parm_id, &info) != HAPI_RESULT_SUCCESS || info.size <= 1)
	{
		return 0;
	}
	const godot::String base_gs = GodotHAPI::Util::Hapi::get_godot_string(session, info.nameSH);
	const godot::CharString base_cs = base_gs.utf8();
	const std::string base(base_cs.get_data() ? base_cs.get_data() : "");
	const std::string given(name_utf8);
	if (base.empty() || given == base || given.size() != base.size() + 1 || given.compare(0, base.size(), base) != 0)
	{
		return 0;
	}
	int idx = -1;
	switch (given.back())
	{
		case 'x':
		case 'r':
		case 'u':
		case '1':
			idx = 0;
			break;
		case 'y':
		case 'g':
		case 'v':
		case '2':
			idx = 1;
			break;
		case 'z':
		case 'b':
		case '3':
			idx = 2;
			break;
		case 'w':
		case 'a':
		case '4':
			idx = 3;
			break;
		default:
			break;
	}
	if (idx >= 0 && idx < info.size)
	{
		out_base_name = base;
		return idx;
	}
	return 0;
}

bool set_float_tuple(HAPI_Session *session, HAPI_NodeId node_id, const char *name_utf8, const float *values, int count)
{
	HAPI_ParmId parm_id = -1;
	if (HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id) == HAPI_RESULT_SUCCESS && parm_id >= 0)
	{
		HAPI_ParmInfo info;
		if (HoudiniApi::GetParmInfo(session, node_id, parm_id, &info) == HAPI_RESULT_SUCCESS)
		{
			const int write_count = (info.size > 0 && info.size < count) ? info.size : count;
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValues(session, node_id, values, info.floatValuesIndex, write_count));
			return true;
		}
	}

	for (int i = 0; i < count; ++i)
	{
		HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValue(session, node_id, name_utf8, i, values[i]));
	}
	return true;
}

bool set_int_tuple(HAPI_Session *session, HAPI_NodeId node_id, const char *name_utf8, const int *values, int count)
{
	HAPI_ParmId parm_id = -1;
	if (HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id) == HAPI_RESULT_SUCCESS && parm_id >= 0)
	{
		HAPI_ParmInfo info;
		if (HoudiniApi::GetParmInfo(session, node_id, parm_id, &info) == HAPI_RESULT_SUCCESS)
		{
			const int write_count = (info.size > 0 && info.size < count) ? info.size : count;
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValues(session, node_id, values, info.intValuesIndex, write_count));
			return true;
		}
	}

	for (int i = 0; i < count; ++i)
	{
		HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValue(session, node_id, name_utf8, i, values[i]));
	}
	return true;
}

void set_parm_impl(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, godot::Variant *value, bool wait)
{
	if (session_mgr == nullptr || value == nullptr)
	{
		return;
	}

	HAPI_Session *session = session_mgr->get_session();
	const godot::CharString name_cs = parm_name.utf8();
	const char *name_utf8 = name_cs.get_data();

	switch (value->get_type())
	{
		case godot::Variant::Type::BOOL:
		{
			const int int_value = value->operator bool() ? 1 : 0;
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValue(session, node_id, name_utf8, 0, int_value));
			break;
		}
		case godot::Variant::Type::INT:
		{
			const int int_value = value->operator int();
			std::string base_name;
			const int idx = resolve_tuple_component_index(session, node_id, name_utf8, base_name);
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValue(session, node_id, base_name.c_str(), idx, int_value));
			break;
		}
		case godot::Variant::Type::FLOAT:
		{
			const float float_value = value->operator float();
			std::string base_name;
			const int idx = resolve_tuple_component_index(session, node_id, name_utf8, base_name);
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValue(session, node_id, base_name.c_str(), idx, float_value));
			break;
		}
		case godot::Variant::Type::STRING:
		{
			const godot::String string_value = value->operator godot::String();
			const godot::CharString str_cs = string_value.utf8();
			HAPI_ParmId parm_id = -1;
			HOUDINI_CHECK_ERROR(HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id));
			if (parm_id >= 0)
			{
				HOUDINI_CHECK_ERROR(HoudiniApi::SetParmStringValue(session, node_id, str_cs.get_data(), parm_id, 0));
			}
			break;
		}
		case godot::Variant::Type::VECTOR2:
		{
			const godot::Vector2 v = value->operator godot::Vector2();
			const float arr[2] = {v.x, v.y};
			set_float_tuple(session, node_id, name_utf8, arr, 2);
			break;
		}
		case godot::Variant::Type::VECTOR3:
		{
			const godot::Vector3 v = value->operator godot::Vector3();
			const float arr[3] = {v.x, v.y, v.z};
			set_float_tuple(session, node_id, name_utf8, arr, 3);
			break;
		}
		case godot::Variant::Type::VECTOR4:
		{
			const godot::Vector4 v = value->operator godot::Vector4();
			const float arr[4] = {v.x, v.y, v.z, v.w};
			set_float_tuple(session, node_id, name_utf8, arr, 4);
			break;
		}
		case godot::Variant::Type::COLOR:
		{
			const godot::Color c = value->operator godot::Color();
			const float arr[4] = {c.r, c.g, c.b, c.a};
			set_float_tuple(session, node_id, name_utf8, arr, 4);
			break;
		}
		case godot::Variant::Type::VECTOR2I:
		{
			const godot::Vector2i v = value->operator godot::Vector2i();
			const int arr[2] = {v.x, v.y};
			set_int_tuple(session, node_id, name_utf8, arr, 2);
			break;
		}
		case godot::Variant::Type::VECTOR3I:
		{
			const godot::Vector3i v = value->operator godot::Vector3i();
			const int arr[3] = {v.x, v.y, v.z};
			set_int_tuple(session, node_id, name_utf8, arr, 3);
			break;
		}
		case godot::Variant::Type::VECTOR4I:
		{
			const godot::Vector4i v = value->operator godot::Vector4i();
			const int arr[4] = {v.x, v.y, v.z, v.w};
			set_int_tuple(session, node_id, name_utf8, arr, 4);
			break;
		}
		case godot::Variant::Type::PACKED_STRING_ARRAY:
		{
			const godot::PackedStringArray strings = value->operator godot::PackedStringArray();
			HAPI_ParmId parm_id = -1;
			HOUDINI_CHECK_ERROR(HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id));
			if (parm_id >= 0)
			{
				for (int i = 0; i < strings.size(); ++i)
				{
					const godot::CharString str_cs = strings[i].utf8();
					HOUDINI_CHECK_ERROR(HoudiniApi::SetParmStringValue(session, node_id, str_cs.get_data(), parm_id, i));
				}
			}
			break;
		}
		case godot::Variant::Type::ARRAY:
		{
			const godot::Array arr = value->operator godot::Array();
			if (arr.is_empty())
			{
				break;
			}
			const godot::Variant::Type elem_type = arr[0].get_type();
			if (elem_type == godot::Variant::Type::STRING)
			{
				HAPI_ParmId parm_id = -1;
				HOUDINI_CHECK_ERROR(HoudiniApi::GetParmIdFromName(session, node_id, name_utf8, &parm_id));
				if (parm_id >= 0)
				{
					for (int i = 0; i < arr.size(); ++i)
					{
						const godot::CharString str_cs = arr[i].operator godot::String().utf8();
						HOUDINI_CHECK_ERROR(HoudiniApi::SetParmStringValue(session, node_id, str_cs.get_data(), parm_id, i));
					}
				}
			}
			else if (elem_type == godot::Variant::Type::INT || elem_type == godot::Variant::Type::BOOL)
			{
				std::vector<int> vals(static_cast<size_t>(arr.size()));
				for (int i = 0; i < arr.size(); ++i)
				{
					vals[static_cast<size_t>(i)] = arr[i].operator int();
				}
				set_int_tuple(session, node_id, name_utf8, vals.data(), static_cast<int>(vals.size()));
			}
			else if (elem_type == godot::Variant::Type::FLOAT)
			{
				std::vector<float> vals(static_cast<size_t>(arr.size()));
				for (int i = 0; i < arr.size(); ++i)
				{
					vals[static_cast<size_t>(i)] = arr[i].operator float();
				}
				set_float_tuple(session, node_id, name_utf8, vals.data(), static_cast<int>(vals.size()));
			}
			break;
		}
		default:
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::PARM, "Unsupported Variant type for parameter '" + parm_name + "'");
			return;
	}

	if (wait)
	{
		session_mgr->wait_for_ready();
	}
}
} // namespace

void set_parm(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value)
{
	set_parm_impl(session_mgr, node_id, parm_name, value, true);
}

void set_parm_no_wait(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value)
{
	set_parm_impl(session_mgr, node_id, parm_name, value, false);
}

bool revert_parm_to_default(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, int index)
{
	if (session_mgr == nullptr || !session_mgr->is_session_active() || node_id < 0 || parm_name.is_empty())
	{
		return false;
	}

	HAPI_Session *session = session_mgr->get_session();
	const godot::CharString name_cs = parm_name.utf8();
	HAPI_Result res = HAPI_RESULT_FAILURE;
	if (index < 0)
	{
		res = HoudiniApi::RevertParmToDefaults(session, node_id, name_cs.get_data());
	}
	else
	{
		res = HoudiniApi::RevertParmToDefault(session, node_id, name_cs.get_data(), index);
	}

	if (res != HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::PARM,
				"Failed to revert parameter '" + parm_name + "' to default: " + GodotHAPI::Util::Hapi::get_last_error(session).c_str());
		return false;
	}

	session_mgr->wait_for_ready();
	return true;
}

bool revert_all_parms_to_default(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	if (session_mgr == nullptr || !session_mgr->is_session_active() || node_id < 0)
	{
		return false;
	}

	HAPI_Session *session = session_mgr->get_session();
	HAPI_NodeInfo node_info{};
	if (HoudiniApi::GetNodeInfo(session, node_id, &node_info) != HAPI_RESULT_SUCCESS || node_info.parmCount <= 0)
	{
		return false;
	}

	std::vector<HAPI_ParmInfo> parm_infos(static_cast<size_t>(node_info.parmCount));
	if (HoudiniApi::GetParameters(session, node_id, parm_infos.data(), 0, node_info.parmCount) != HAPI_RESULT_SUCCESS)
	{
		return false;
	}

	std::vector<HAPI_StringHandle> name_handles;
	name_handles.reserve(parm_infos.size());
	for (const HAPI_ParmInfo &p : parm_infos)
	{
		if (p.invisible || p.isChildOfMultiParm)
		{
			continue;
		}
		if (p.type == HAPI_PARMTYPE_FOLDER || p.type == HAPI_PARMTYPE_FOLDERLIST || p.type == HAPI_PARMTYPE_FOLDERLIST_RADIO ||
				p.type == HAPI_PARMTYPE_LABEL || p.type == HAPI_PARMTYPE_SEPARATOR || p.type == HAPI_PARMTYPE_BUTTON)
		{
			continue;
		}
		if (p.nameSH > 0)
		{
			name_handles.push_back(p.nameSH);
		}
	}

	if (name_handles.empty())
	{
		return true;
	}

	const std::vector<godot::String> names =
			GodotHAPI::Util::Hapi::get_strings_batch(session, name_handles.data(), static_cast<int>(name_handles.size()));
	for (const godot::String &parm_name : names)
	{
		if (parm_name.is_empty())
		{
			continue;
		}
		const godot::CharString name_cs = parm_name.utf8();
		HoudiniApi::RevertParmToDefaults(session, node_id, name_cs.get_data());
	}

	session_mgr->wait_for_ready();
	return true;
}

bool set_ramp_parm(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, const godot::Array &stops)
{
	if (session_mgr == nullptr || !session_mgr->is_session_active() || node_id < 0 || parm_name.is_empty())
	{
		return false;
	}

	HAPI_Session *session = session_mgr->get_session();
	const godot::CharString name_cs = parm_name.utf8();
	const int stop_count = stops.size();

	// 1. Resize the ramp multiparm to the target number of stops.
	if (HoudiniApi::SetParmIntValue(session, node_id, name_cs.get_data(), 0, stop_count) != HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::PARM,
				"Failed to set ramp stop count on '" + parm_name + "': " + GodotHAPI::Util::Hapi::get_last_error(session).c_str());
		return false;
	}

	if (stop_count <= 0)
	{
		session_mgr->wait_for_ready();
		return true;
	}

	// 2. Query updated parameter infos so we write each stop's pos / value(or color) / interp
	// directly by HAPI_ParmInfo indices regardless of naming conventions or start offset.
	HAPI_ParmId ramp_parm_id = -1;
	if (HoudiniApi::GetParmIdFromName(session, node_id, name_cs.get_data(), &ramp_parm_id) != HAPI_RESULT_SUCCESS || ramp_parm_id < 0)
	{
		return false;
	}

	HAPI_NodeInfo node_info;
	if (HoudiniApi::GetNodeInfo(session, node_id, &node_info) != HAPI_RESULT_SUCCESS || node_info.parmCount <= 0)
	{
		return false;
	}

	std::vector<HAPI_ParmInfo> parm_infos(static_cast<size_t>(node_info.parmCount));
	if (HoudiniApi::GetParameters(session, node_id, parm_infos.data(), 0, node_info.parmCount) != HAPI_RESULT_SUCCESS)
	{
		return false;
	}

	HAPI_ParmInfo ramp_info{};
	bool found_ramp = false;
	std::unordered_map<int, std::vector<const HAPI_ParmInfo *>> children_by_instance;
	for (const HAPI_ParmInfo &p : parm_infos)
	{
		if (p.id == ramp_parm_id)
		{
			ramp_info = p;
			found_ramp = true;
		}
		else if (p.parentId == ramp_parm_id)
		{
			children_by_instance[p.instanceNum].push_back(&p);
		}
	}

	if (!found_ramp)
	{
		return false;
	}

	const bool is_color_ramp = (ramp_info.rampType == HAPI_RAMPTYPE_COLOR);
	const int start_offset = ramp_info.instanceStartOffset;

	for (int i = 0; i < stop_count; ++i)
	{
		const godot::Variant &stop_var = stops[i];
		if (stop_var.get_type() != godot::Variant::DICTIONARY)
		{
			continue;
		}
		const godot::Dictionary stop = stop_var;
		const int instance_num = start_offset + i;
		auto it = children_by_instance.find(instance_num);
		if (it == children_by_instance.end())
		{
			continue;
		}

		// Houdini ramp instance children arrive in order: [0]=pos (float), [1]=value/color (float/color), [2]=interp (int).
		const auto &kids = it->second;
		if (kids.size() >= 1 && stop.has("pos"))
		{
			const float pos = static_cast<float>(stop["pos"]);
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValues(session, node_id, &pos, kids[0]->floatValuesIndex, 1));
		}
		if (kids.size() >= 2 && stop.has("value"))
		{
			const godot::Variant val = stop["value"];
			if (is_color_ramp || kids[1]->type == HAPI_PARMTYPE_COLOR || kids[1]->size >= 3)
			{
				godot::Color c = (val.get_type() == godot::Variant::COLOR) ? godot::Color(val) : godot::Color(1.0f, 1.0f, 1.0f);
				const float rgb[4] = {c.r, c.g, c.b, c.a};
				const int write_n = std::min(kids[1]->size > 0 ? kids[1]->size : 3, 4);
				HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValues(session, node_id, rgb, kids[1]->floatValuesIndex, write_n));
			}
			else
			{
				const float fval = static_cast<float>(val);
				HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValues(session, node_id, &fval, kids[1]->floatValuesIndex, 1));
			}
		}
		if (kids.size() >= 3 && stop.has("interp"))
		{
			const int interp = static_cast<int>(stop["interp"]);
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValues(session, node_id, &interp, kids[2]->intValuesIndex, 1));
		}
	}

	session_mgr->wait_for_ready();
	return true;
}

void remove_multiparm_instance(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position)
{
	HOUDINI_CHECK_ERROR(HoudiniApi::RemoveMultiparmInstance(session_mgr->get_session(), node_id, parm_id, instance_position));
}

void insert_multiparm_instance(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position)
{
	HOUDINI_CHECK_ERROR(HoudiniApi::InsertMultiparmInstance(session_mgr->get_session(), node_id, parm_id, instance_position));
}
} // namespace Parm
} // namespace Util
} // namespace GodotHAPI
