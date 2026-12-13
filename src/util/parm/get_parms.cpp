#include "get_parms.h"
#include "hapi/houdini_api.h"
#include "util/houdini_util.h"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string.hpp>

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
// Bulk-fetched node parameter snapshot so building the full parameter tree takes
// O(1) HAPI IPC calls + O(P) tree traversal instead of O(P) IPC calls and O(P^2) scans.
struct ParmBatchData
{
	std::vector<HAPI_ParmInfo> parm_infos;
	std::vector<int> int_values;
	std::vector<float> float_values;
	std::vector<HAPI_StringHandle> string_handles;
	std::vector<HAPI_ParmChoiceInfo> choice_infos;

	// Tag entries resolved immediately while iterating tags (HAPI reuses transient
	// string handles across subsequent GetParmTagName / GetParmTagValue calls).
	struct ParmTagEntry
	{
		godot::String name;
		godot::String value;
	};
	std::unordered_map<int, std::vector<ParmTagEntry>> tags_by_parm_index;

	// Parent parmId -> ordered list of child indices into parm_infos.
	std::unordered_map<HAPI_ParmId, std::vector<int>> children_by_parent;

	// All resolved strings keyed by HAPI_StringHandle.
	std::unordered_map<HAPI_StringHandle, godot::String> resolved_strings;

	godot::String str(HAPI_StringHandle handle) const
	{
		if (handle <= 0)
		{
			return godot::String();
		}
		auto it = resolved_strings.find(handle);
		return it != resolved_strings.end() ? it->second : godot::String();
	}
};

godot::Dictionary build_parm_dict(const ParmBatchData &batch, int parm_index)
{
	godot::Dictionary parm_dict;
	const HAPI_ParmInfo &parm = batch.parm_infos[parm_index];

	// Basic parameter info
	parm_dict["id"] = parm.id;
	parm_dict["type"] = static_cast<int>(parm.type);
	parm_dict["script_type"] = static_cast<int>(parm.scriptType);
	parm_dict["size"] = parm.size;
	parm_dict["visible"] = !parm.invisible;
	parm_dict["disabled"] = static_cast<bool>(parm.disabled);
	parm_dict["name"] = batch.str(parm.nameSH);
	parm_dict["label"] = batch.str(parm.labelSH);
	parm_dict["help"] = batch.str(parm.helpSH);
	parm_dict["type_info"] = batch.str(parm.typeInfoSH);
	parm_dict["permissions"] = static_cast<int>(parm.permissions);
	parm_dict["join_next"] = static_cast<bool>(parm.joinNext);
	parm_dict["label_none"] = static_cast<bool>(parm.labelNone);
	parm_dict["has_min"] = static_cast<bool>(parm.hasMin);
	parm_dict["has_max"] = static_cast<bool>(parm.hasMax);
	parm_dict["min"] = parm.min;
	parm_dict["max"] = parm.max;
	parm_dict["has_ui_min"] = static_cast<bool>(parm.hasUIMin);
	parm_dict["has_ui_max"] = static_cast<bool>(parm.hasUIMax);
	parm_dict["ui_min"] = parm.UIMin;
	parm_dict["ui_max"] = parm.UIMax;
	parm_dict["choice_list_type"] = static_cast<int>(parm.choiceListType);
	parm_dict["use_menu_item_token_as_value"] = static_cast<bool>(parm.useMenuItemTokenAsValue);
	parm_dict["ramp_type"] = static_cast<int>(parm.rampType);
	parm_dict["is_logarithmic"] = (parm.scriptType == HAPI_PRM_SCRIPT_TYPE_FLOAT_LOG || parm.scriptType == HAPI_PRM_SCRIPT_TYPE_INT_LOG);
	parm_dict["is_child_of_multiparm"] = static_cast<bool>(parm.isChildOfMultiParm);
	parm_dict["instance_num"] = parm.instanceNum;

	// Parameter tags (if any were fetched) + derived UI hints (unit, multiline code editor, resource picker)
	auto tag_it = batch.tags_by_parm_index.find(parm_index);
	if (tag_it != batch.tags_by_parm_index.end() && !tag_it->second.empty())
	{
		godot::Dictionary tags;
		godot::String unit_str;
		bool is_multiline = false;
		godot::String editor_lang;
		int editor_lines = 0;
		bool is_resource_ref = false;
		godot::String resource_type;

		for (const auto &tag : tag_it->second)
		{
			tags[tag.name] = tag.value;
			if (tag.name == "units" && !tag.value.is_empty())
			{
				unit_str = tag.value;
				// Houdini sometimes formats simple units with a trailing exponent 1 (e.g. "m1", "s1").
				if (unit_str.ends_with("1") && unit_str.length() >= 2 && !unit_str.ends_with("-1"))
				{
					const char32_t prev = unit_str[unit_str.length() - 2];
					if ((prev >= 'a' && prev <= 'z') || (prev >= 'A' && prev <= 'Z'))
					{
						unit_str = unit_str.substr(0, unit_str.length() - 1);
					}
				}
			}
			else if (tag.name == "editor")
			{
				if (tag.value == "1" || tag.value.to_lower() == "true")
				{
					is_multiline = true;
				}
			}
			else if (tag.name == "editorlang" && !tag.value.is_empty())
			{
				editor_lang = tag.value.to_lower();
				is_multiline = true;
			}
			else if (tag.name == "editorlines" && tag.value.is_valid_int())
			{
				editor_lines = tag.value.to_int();
			}
			else if (tag.name == "godot_resource" || tag.name == "godot_resource" || tag.name == "houdini_resource_type" ||
					tag.name == "heu_asset_path" || tag.name == "unreal_ref")
			{
				is_resource_ref = true;
				if (!tag.value.is_empty() && tag.value != "1" && tag.value.to_lower() != "true" && resource_type.is_empty())
				{
					resource_type = tag.value;
				}
			}
		}

		parm_dict["tags"] = tags;
		if (!unit_str.is_empty())
		{
			parm_dict["unit"] = unit_str;
		}
		if (is_multiline)
		{
			parm_dict["is_multiline"] = true;
		}
		if (!editor_lang.is_empty())
		{
			parm_dict["editor_lang"] = editor_lang;
		}
		if (editor_lines > 0)
		{
			parm_dict["editor_lines"] = editor_lines;
		}
		if (is_resource_ref)
		{
			parm_dict["is_resource_ref"] = true;
			parm_dict["resource_type"] = resource_type.is_empty() ? godot::String("Resource") : resource_type;
		}
	}

	// Parameter values sliced out of the bulk arrays
	if (parm.type >= HAPI_PARMTYPE_INT_START && parm.type <= HAPI_PARMTYPE_INT_END)
	{
		godot::Array values;
		if (parm.size > 0 && parm.intValuesIndex >= 0 &&
				static_cast<size_t>(parm.intValuesIndex + parm.size) <= batch.int_values.size())
		{
			values.resize(parm.size);
			for (int j = 0; j < parm.size; ++j)
			{
				values[j] = batch.int_values[static_cast<size_t>(parm.intValuesIndex + j)];
			}
		}
		parm_dict["values"] = values;

		if (parm.type == HAPI_PARMTYPE_MULTIPARMLIST)
		{
			parm_dict["instance_count"] = parm.instanceCount;
			parm_dict["instance_length"] = parm.instanceLength;
			parm_dict["instance_start_offset"] = parm.instanceStartOffset;
		}
	}
	else if (parm.type >= HAPI_PARMTYPE_FLOAT_START && parm.type <= HAPI_PARMTYPE_FLOAT_END)
	{
		godot::Array values;
		if (parm.size > 0 && parm.floatValuesIndex >= 0 &&
				static_cast<size_t>(parm.floatValuesIndex + parm.size) <= batch.float_values.size())
		{
			values.resize(parm.size);
			for (int j = 0; j < parm.size; ++j)
			{
				values[j] = batch.float_values[static_cast<size_t>(parm.floatValuesIndex + j)];
			}
		}
		parm_dict["values"] = values;
	}
	else if ((parm.type >= HAPI_PARMTYPE_STRING_START && parm.type <= HAPI_PARMTYPE_STRING_END) || parm.type == HAPI_PARMTYPE_PATH_FILE_DIR)
	{
		godot::Array values;
		if (parm.size > 0 && parm.stringValuesIndex >= 0 &&
				static_cast<size_t>(parm.stringValuesIndex + parm.size) <= batch.string_handles.size())
		{
			values.resize(parm.size);
			for (int j = 0; j < parm.size; ++j)
			{
				values[j] = batch.str(batch.string_handles[static_cast<size_t>(parm.stringValuesIndex + j)]);
			}
		}
		parm_dict["values"] = values;
	}

	// Hierarchical parameters using pre-built O(1) parent -> children lookup
	if (parm.type == HAPI_PARMTYPE_FOLDER || parm.type == HAPI_PARMTYPE_FOLDERLIST || parm.type == HAPI_PARMTYPE_FOLDERLIST_RADIO ||
			parm.type == HAPI_PARMTYPE_MULTIPARMLIST)
	{
		auto child_it = batch.children_by_parent.find(parm.id);
		if (parm.type == HAPI_PARMTYPE_MULTIPARMLIST)
		{
			godot::Array instances;
			instances.resize(parm.instanceCount);
			for (int instance = 0; instance < parm.instanceCount; ++instance)
			{
				instances[instance] = godot::Array();
			}
			if (child_it != batch.children_by_parent.end())
			{
				const int start_offset = parm.instanceStartOffset;
				for (int child_idx : child_it->second)
				{
					const int slot = batch.parm_infos[child_idx].instanceNum - start_offset;
					if (slot >= 0 && slot < parm.instanceCount)
					{
						godot::Array instance_children = instances[slot];
						instance_children.append(build_parm_dict(batch, child_idx));
						instances[slot] = instance_children;
					}
				}
			}
			parm_dict["instances"] = instances;
		}
		else
		{
			godot::Array children;
			if (child_it != batch.children_by_parent.end())
			{
				children.resize(static_cast<int>(child_it->second.size()));
				for (size_t c = 0; c < child_it->second.size(); ++c)
				{
					children[static_cast<int>(c)] = build_parm_dict(batch, child_it->second[c]);
				}
			}
			parm_dict["children"] = children;
		}
	}

	// Choice lists sliced out of the bulk choice_infos array
	if (parm.choiceCount > 0 && parm.choiceIndex >= 0 &&
			static_cast<size_t>(parm.choiceIndex + parm.choiceCount) <= batch.choice_infos.size())
	{
		godot::Array choices;
		choices.resize(parm.choiceCount);
		for (int j = 0; j < parm.choiceCount; ++j)
		{
			const HAPI_ParmChoiceInfo &choice = batch.choice_infos[static_cast<size_t>(parm.choiceIndex + j)];
			godot::Dictionary choice_dict;
			choice_dict["value"] = batch.str(choice.valueSH);
			choice_dict["label"] = batch.str(choice.labelSH);
			choices[j] = choice_dict;
		}
		parm_dict["choices"] = choices;
	}

	return parm_dict;
}
} // namespace

godot::Dictionary get_parm_dict(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	godot::Dictionary result;

	HAPI_Session *session = session_mgr != nullptr ? session_mgr->get_session() : nullptr;
	if (!session || node_id < 0)
	{
		return result;
	}

	HAPI_NodeInfo node_info;
	if (HoudiniApi::GetNodeInfo(session, node_id, &node_info) != HAPI_RESULT_SUCCESS || node_info.parmCount <= 0)
	{
		return result;
	}

	ParmBatchData batch;
	batch.parm_infos.resize(static_cast<size_t>(node_info.parmCount));
	if (HoudiniApi::GetParameters(session, node_id, batch.parm_infos.data(), 0, node_info.parmCount) != HAPI_RESULT_SUCCESS)
	{
		return result;
	}

	// 1. Bulk-fetch all parameter value arrays & choice lists in 4 HAPI calls total.
	if (node_info.parmIntValueCount > 0)
	{
		batch.int_values.resize(static_cast<size_t>(node_info.parmIntValueCount));
		if (HoudiniApi::GetParmIntValues(session, node_id, batch.int_values.data(), 0, node_info.parmIntValueCount) != HAPI_RESULT_SUCCESS)
		{
			batch.int_values.clear();
		}
	}
	if (node_info.parmFloatValueCount > 0)
	{
		batch.float_values.resize(static_cast<size_t>(node_info.parmFloatValueCount));
		if (HoudiniApi::GetParmFloatValues(session, node_id, batch.float_values.data(), 0, node_info.parmFloatValueCount) != HAPI_RESULT_SUCCESS)
		{
			batch.float_values.clear();
		}
	}
	if (node_info.parmStringValueCount > 0)
	{
		batch.string_handles.resize(static_cast<size_t>(node_info.parmStringValueCount));
		if (HoudiniApi::GetParmStringValues(session, node_id, true, batch.string_handles.data(), 0, node_info.parmStringValueCount) != HAPI_RESULT_SUCCESS)
		{
			batch.string_handles.clear();
		}
	}
	if (node_info.parmChoiceCount > 0)
	{
		batch.choice_infos.resize(static_cast<size_t>(node_info.parmChoiceCount));
		if (HoudiniApi::GetParmChoiceLists(session, node_id, batch.choice_infos.data(), 0, node_info.parmChoiceCount) != HAPI_RESULT_SUCCESS)
		{
			batch.choice_infos.clear();
		}
	}

	// 2. Build parent -> children map in O(P) and gather all string handles to resolve in one batch.
	std::vector<HAPI_StringHandle> all_handles;
	all_handles.reserve(static_cast<size_t>(node_info.parmCount) * 4 + batch.string_handles.size() + batch.choice_infos.size() * 2);

	std::vector<int> top_level_indices;
	for (int i = 0; i < node_info.parmCount; ++i)
	{
		const HAPI_ParmInfo &parm = batch.parm_infos[static_cast<size_t>(i)];
		if (parm.parentId == -1)
		{
			if (!parm.invisible)
			{
				top_level_indices.push_back(i);
			}
		}
		else
		{
			batch.children_by_parent[parm.parentId].push_back(i);
		}

		all_handles.push_back(parm.nameSH);
		all_handles.push_back(parm.labelSH);
		all_handles.push_back(parm.helpSH);
		all_handles.push_back(parm.typeInfoSH);

		if (parm.tagCount > 0)
		{
			std::vector<ParmBatchData::ParmTagEntry> tag_list;
			tag_list.reserve(static_cast<size_t>(parm.tagCount));
			for (int t = 0; t < parm.tagCount; ++t)
			{
				HAPI_StringHandle tag_name_sh = 0;
				if (HoudiniApi::GetParmTagName(session, node_id, parm.id, t, &tag_name_sh) == HAPI_RESULT_SUCCESS)
				{
					// Resolve immediately: HAPI_GetParmTagName / GetParmTagValue handles are
					// only guaranteed valid until the next call to those functions.
					const std::string tag_name = GodotHAPI::Util::Hapi::get_string(session, tag_name_sh);
					if (tag_name.empty())
					{
						continue;
					}
					ParmBatchData::ParmTagEntry entry;
					entry.name = godot::String::utf8(tag_name.c_str());
					HAPI_StringHandle tag_val_sh = 0;
					if (HoudiniApi::GetParmTagValue(session, node_id, parm.id, tag_name.c_str(), &tag_val_sh) == HAPI_RESULT_SUCCESS &&
							tag_val_sh > 0)
					{
						const std::string tag_val = GodotHAPI::Util::Hapi::get_string(session, tag_val_sh);
						entry.value = godot::String::utf8(tag_val.c_str());
					}
					tag_list.push_back(std::move(entry));
				}
			}
			if (!tag_list.empty())
			{
				batch.tags_by_parm_index.emplace(i, std::move(tag_list));
			}
		}
	}

	for (HAPI_StringHandle sh : batch.string_handles)
	{
		all_handles.push_back(sh);
	}
	for (const HAPI_ParmChoiceInfo &choice : batch.choice_infos)
	{
		all_handles.push_back(choice.valueSH);
		all_handles.push_back(choice.labelSH);
	}

	// 3. Resolve all collected handles in a single deduplicated HAPI batch call.
	if (!all_handles.empty())
	{
		const std::vector<godot::String> resolved =
				GodotHAPI::Util::Hapi::get_strings_batch(session, all_handles.data(), static_cast<int>(all_handles.size()));
		batch.resolved_strings.reserve(all_handles.size());
		for (size_t i = 0; i < all_handles.size() && i < resolved.size(); ++i)
		{
			if (all_handles[i] > 0)
			{
				batch.resolved_strings.emplace(all_handles[i], resolved[i]);
			}
		}
	}

	// 4. Assemble the Godot dictionary tree purely in memory (zero further HAPI calls).
	for (int idx : top_level_indices)
	{
		const HAPI_ParmInfo &parm = batch.parm_infos[static_cast<size_t>(idx)];
		result[batch.str(parm.nameSH)] = build_parm_dict(batch, idx);
	}

	return result;
}

} // namespace Parm
} // namespace Util
} // namespace GodotHAPI
