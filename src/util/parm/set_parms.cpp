#include "util/parm/set_parms.h"

#include "hapi/houdini_api.h"
#include "util/hego_util.h"
#include "util/log/log.h"

#include <godot_cpp/variant/color.hpp>

namespace HEGo
{
namespace Util
{
namespace Parm
{
namespace
{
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

void set_parm_impl(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, const godot::String &parm_name, godot::Variant *value, bool wait)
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
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmIntValue(session, node_id, name_utf8, 0, int_value));
			break;
		}
		case godot::Variant::Type::FLOAT:
		{
			const float float_value = value->operator float();
			HOUDINI_CHECK_ERROR(HoudiniApi::SetParmFloatValue(session, node_id, name_utf8, 0, float_value));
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
		default:
			HEGo::Util::Log::error(HEGo::Util::Log::Category::PARM, "Unsupported Variant type for parameter '" + parm_name + "'");
			return;
	}

	if (wait)
	{
		session_mgr->wait_for_ready();
	}
}
} // namespace

void set_parm(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value)
{
	set_parm_impl(session_mgr, node_id, parm_name, value, true);
}

void set_parm_no_wait(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, godot::String parm_name, godot::Variant *value)
{
	set_parm_impl(session_mgr, node_id, parm_name, value, false);
}

void remove_multiparm_instance(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position)
{
	HOUDINI_CHECK_ERROR(HoudiniApi::RemoveMultiparmInstance(session_mgr->get_session(), node_id, parm_id, instance_position));
}

void insert_multiparm_instance(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, HAPI_ParmId parm_id, int instance_position)
{
	HOUDINI_CHECK_ERROR(HoudiniApi::InsertMultiparmInstance(session_mgr->get_session(), node_id, parm_id, instance_position));
}
} // namespace Parm
} // namespace Util
} // namespace HEGo
