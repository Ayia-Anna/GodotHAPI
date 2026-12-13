#include "util/handle/handle_query.h"

#include "hapi/houdini_api.h"
#include "houdini_engine.h"
#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include <unordered_map>
#include <vector>

using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{
namespace
{
bool handle_session_ready()
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	return api != nullptr && api->get_session_manager() != nullptr && api->get_session_manager()->is_session_active();
}
} // namespace

godot::Ref<HoudiniTask> HoudiniHandleQuery::get_handles(int asset_node_id)
{
	if (!handle_session_ready() || asset_node_id < 0)
	{
		return make_failed("Cannot query handles - invalid node or inactive session.", "Get 3D handles", asset_node_id);
	}

	return submit("Get 3D handles", asset_node_id, [asset_node_id](HoudiniSessionManager *mgr) -> godot::Variant {
		godot::Array result;
		HAPI_Session *session = mgr->get_session();

		HAPI_AssetInfo asset_info{};
		if (HoudiniApi::GetAssetInfo(session, asset_node_id, &asset_info) != HAPI_RESULT_SUCCESS || asset_info.handleCount <= 0)
		{
			return result;
		}

		const int handle_count = asset_info.handleCount;
		std::vector<HAPI_HandleInfo> handles(static_cast<size_t>(handle_count));
		if (HoudiniApi::GetHandleInfo(session, asset_node_id, handles.data(), 0, handle_count) != HAPI_RESULT_SUCCESS)
		{
			return result;
		}

		std::vector<std::vector<HAPI_HandleBindingInfo>> all_bindings(static_cast<size_t>(handle_count));
		std::vector<HAPI_StringHandle> str_handles;
		str_handles.reserve(static_cast<size_t>(handle_count) * 8);

		for (int i = 0; i < handle_count; ++i)
		{
			const HAPI_HandleInfo &h = handles[static_cast<size_t>(i)];
			str_handles.push_back(h.nameSH);
			str_handles.push_back(h.typeNameSH);
			if (h.bindingsCount > 0)
			{
				all_bindings[static_cast<size_t>(i)].resize(static_cast<size_t>(h.bindingsCount));
				if (HoudiniApi::GetHandleBindingInfo(
							session, asset_node_id, i, all_bindings[static_cast<size_t>(i)].data(), 0, h.bindingsCount) == HAPI_RESULT_SUCCESS)
				{
					for (const HAPI_HandleBindingInfo &b : all_bindings[static_cast<size_t>(i)])
					{
						str_handles.push_back(b.handleParmNameSH);
						str_handles.push_back(b.assetParmNameSH);
					}
				}
				else
				{
					all_bindings[static_cast<size_t>(i)].clear();
				}
			}
		}

		std::unordered_map<HAPI_StringHandle, godot::String> resolved;
		if (!str_handles.empty())
		{
			const std::vector<godot::String> strings =
					GodotHAPI::Util::Hapi::get_strings_batch(session, str_handles.data(), static_cast<int>(str_handles.size()));
			resolved.reserve(str_handles.size());
			for (size_t i = 0; i < str_handles.size() && i < strings.size(); ++i)
			{
				if (str_handles[i] > 0)
				{
					resolved.emplace(str_handles[i], strings[i]);
				}
			}
		}

		auto lookup_str = [&resolved](HAPI_StringHandle sh) -> godot::String {
			auto it = resolved.find(sh);
			return it != resolved.end() ? it->second : godot::String();
		};

		for (int i = 0; i < handle_count; ++i)
		{
			const HAPI_HandleInfo &h = handles[static_cast<size_t>(i)];
			godot::Dictionary hdict;
			hdict["name"] = lookup_str(h.nameSH);
			hdict["type_name"] = lookup_str(h.typeNameSH);

			godot::Dictionary bdict;
			for (const HAPI_HandleBindingInfo &b : all_bindings[static_cast<size_t>(i)])
			{
				const godot::String handle_parm = lookup_str(b.handleParmNameSH);
				const godot::String asset_parm = lookup_str(b.assetParmNameSH);
				if (handle_parm.is_empty() || asset_parm.is_empty())
				{
					continue;
				}
				float cur_val = 0.0f;
				const godot::CharString ap_cs = asset_parm.utf8();
				HoudiniApi::GetParmFloatValue(session, asset_node_id, ap_cs.get_data(), b.assetParmIndex, &cur_val);

				godot::Dictionary entry;
				entry["asset_parm"] = asset_parm;
				entry["parm_id"] = static_cast<int>(b.assetParmId);
				entry["parm_index"] = b.assetParmIndex;
				entry["value"] = cur_val;
				bdict[handle_parm] = entry;
			}
			hdict["bindings"] = bdict;
			result.append(hdict);
		}

		return result;
	});
}

godot::Ref<HoudiniTask> HoudiniHandleQuery::apply_handle_bindings(int asset_node_id, godot::Array updates)
{
	if (!handle_session_ready() || asset_node_id < 0)
	{
		return make_failed("Cannot apply handle bindings - invalid node or inactive session.", "Apply 3D handle", asset_node_id);
	}

	return submit("Apply 3D handle", asset_node_id, [asset_node_id, updates](HoudiniSessionManager *mgr) -> godot::Variant {
		HAPI_Session *session = mgr->get_session();
		int written = 0;
		for (int i = 0; i < updates.size(); ++i)
		{
			if (updates[i].get_type() != godot::Variant::DICTIONARY)
			{
				continue;
			}
			const godot::Dictionary u = updates[i];
			const godot::String parm_name = u.get("parm_name", "");
			const int index = static_cast<int>(u.get("index", 0));
			const float value = static_cast<float>(u.get("value", 0.0));
			if (parm_name.is_empty())
			{
				continue;
			}
			const godot::CharString name_cs = parm_name.utf8();
			if (HoudiniApi::SetParmFloatValue(session, asset_node_id, name_cs.get_data(), index, value) == HAPI_RESULT_SUCCESS)
			{
				written++;
			}
		}
		mgr->wait_for_ready();
		return written;
	});
}

void HoudiniHandleQuery::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("get_handles", "asset_node_id"), &HoudiniHandleQuery::get_handles);
	godot::ClassDB::bind_method(godot::D_METHOD("apply_handle_bindings", "asset_node_id", "updates"), &HoudiniHandleQuery::apply_handle_bindings);
}

} // namespace GodotHAPI
