#include "util/session/viewport_sync.h"

#include "hapi/houdini_api.h"
#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include "util/task/task_helpers.h"

#include <vector>

namespace GodotHAPI
{
namespace
{
const char *node_type_label(HAPI_NodeType t)
{
	switch (t)
	{
		case HAPI_NODETYPE_SOP:
			return "SOP";
		case HAPI_NODETYPE_OBJ:
			return "OBJ";
		case HAPI_NODETYPE_ROP:
			return "ROP";
		case HAPI_NODETYPE_DOP:
			return "DOP";
		case HAPI_NODETYPE_COP:
			return "COP";
		case HAPI_NODETYPE_COP2:
			return "COP2";
		case HAPI_NODETYPE_SHOP:
			return "SHOP";
		case HAPI_NODETYPE_VOP:
			return "VOP";
		case HAPI_NODETYPE_CHOP:
			return "CHOP";
		case HAPI_NODETYPE_TOP:
			return "TOP";
		default:
			return "OTHER";
	}
}
} // namespace

godot::Ref<HoudiniTask> HoudiniViewportSync::get_houdini_viewport()
{
	return GodotHAPI::Util::Task::submit_failable("Get Houdini viewport", -1,
			[](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant
			{
				HAPI_Viewport vp{};
				if (HoudiniApi::GetViewport(mgr->get_session(), &vp) != HAPI_RESULT_SUCCESS)
				{
					GodotHAPI::Util::Task::fail(task, godot::String("HAPI_GetViewport failed: ") + GodotHAPI::Util::Hapi::get_last_error(mgr->get_session()).c_str());
					return godot::Variant();
				}
				godot::Dictionary out;
				out["position"] = godot::Vector3(vp.position[0], vp.position[1], vp.position[2]);
				out["rotation"] = godot::Quaternion(vp.rotationQuaternion[0], vp.rotationQuaternion[1], vp.rotationQuaternion[2], vp.rotationQuaternion[3]);
				out["offset"] = vp.offset;
				return out;
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::set_houdini_viewport(godot::Vector3 pivot_position, godot::Quaternion rotation, float offset)
{
	const godot::Quaternion q = rotation.normalized();
	return GodotHAPI::Util::Task::submit_failable("Set Houdini viewport", -1,
			[pivot_position, q, offset](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant
			{
				HAPI_Viewport vp{};
				vp.position[0] = pivot_position.x;
				vp.position[1] = pivot_position.y;
				vp.position[2] = pivot_position.z;
				vp.rotationQuaternion[0] = q.x;
				vp.rotationQuaternion[1] = q.y;
				vp.rotationQuaternion[2] = q.z;
				vp.rotationQuaternion[3] = q.w;
				vp.offset = offset;

				if (HoudiniApi::SetViewport(mgr->get_session(), &vp) != HAPI_RESULT_SUCCESS)
				{
					GodotHAPI::Util::Task::fail(task, godot::String("HAPI_SetViewport failed: ") + GodotHAPI::Util::Hapi::get_last_error(mgr->get_session()).c_str());
					return false;
				}
				return true;
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::resolve_node_path(godot::String node_path, int parent_node_id)
{
	return GodotHAPI::Util::Task::submit("Resolve Houdini node path", parent_node_id,
			[node_path, parent_node_id](HoudiniSessionManager *mgr) -> godot::Variant
			{
				if (node_path.is_empty())
				{
					return -1;
				}
				HAPI_NodeId resolved = -1;
				const godot::CharString path_cs = node_path.utf8();
				if (HoudiniApi::GetNodeFromPath(mgr->get_session(), static_cast<HAPI_NodeId>(parent_node_id), path_cs.get_data(), &resolved) != HAPI_RESULT_SUCCESS)
				{
					return -1;
				}
				return static_cast<int>(resolved);
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::get_node_path(int node_id, int relative_to_node_id)
{
	return GodotHAPI::Util::Task::submit("Get Houdini node path", node_id,
			[node_id, relative_to_node_id](HoudiniSessionManager *mgr) -> godot::Variant
			{
				if (node_id < 0)
				{
					return godot::String();
				}
				HAPI_StringHandle sh = -1;
				if (HoudiniApi::GetNodePath(mgr->get_session(), static_cast<HAPI_NodeId>(node_id), static_cast<HAPI_NodeId>(relative_to_node_id), &sh) !=
						HAPI_RESULT_SUCCESS)
				{
					return godot::String();
				}
				return GodotHAPI::Util::Hapi::get_godot_string(mgr->get_session(), sh);
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::list_scene_nodes(godot::String parent_path, bool recursive)
{
	return GodotHAPI::Util::Task::submit("List Houdini scene nodes", -1,
			[parent_path, recursive](HoudiniSessionManager *mgr) -> godot::Variant
			{
				godot::Array result;
				const HAPI_Session *session = mgr->get_session();

				HAPI_NodeId parent_id = -1;
				const godot::String effective_path = parent_path.is_empty() ? godot::String("/obj") : parent_path;
				const godot::CharString path_cs = effective_path.utf8();
				if (HoudiniApi::GetNodeFromPath(session, -1, path_cs.get_data(), &parent_id) != HAPI_RESULT_SUCCESS || parent_id < 0)
				{
					return result;
				}

				int count = 0;
				const HAPI_NodeTypeBits type_filter = HAPI_NODETYPE_OBJ | HAPI_NODETYPE_SOP | HAPI_NODETYPE_COP | HAPI_NODETYPE_COP2;
				if (HoudiniApi::ComposeChildNodeList(session, parent_id, type_filter, HAPI_NODEFLAGS_ANY, recursive, &count) != HAPI_RESULT_SUCCESS || count <= 0)
				{
					return result;
				}

				std::vector<HAPI_NodeId> child_ids(static_cast<size_t>(count));
				if (HoudiniApi::GetComposedChildNodeList(session, parent_id, child_ids.data(), count) != HAPI_RESULT_SUCCESS)
				{
					return result;
				}

				std::vector<HAPI_NodeInfo> infos(static_cast<size_t>(count));
				std::vector<HAPI_StringHandle> name_handles(static_cast<size_t>(count), -1);
				std::vector<HAPI_StringHandle> path_handles(static_cast<size_t>(count), -1);
				std::vector<bool> valid(static_cast<size_t>(count), false);

				for (int i = 0; i < count; ++i)
				{
					if (HoudiniApi::GetNodeInfo(session, child_ids[static_cast<size_t>(i)], &infos[static_cast<size_t>(i)]) == HAPI_RESULT_SUCCESS)
					{
						valid[static_cast<size_t>(i)] = true;
						name_handles[static_cast<size_t>(i)] = infos[static_cast<size_t>(i)].nameSH;
						HoudiniApi::GetNodePath(session, child_ids[static_cast<size_t>(i)], -1, &path_handles[static_cast<size_t>(i)]);
					}
				}

				const std::vector<godot::String> names = GodotHAPI::Util::Hapi::get_strings_batch(session, name_handles.data(), count);
				const std::vector<godot::String> paths = GodotHAPI::Util::Hapi::get_strings_batch(session, path_handles.data(), count);

				for (int i = 0; i < count; ++i)
				{
					if (!valid[static_cast<size_t>(i)])
					{
						continue;
					}
					const HAPI_NodeInfo &ni = infos[static_cast<size_t>(i)];
					godot::Dictionary entry;
					entry["id"] = static_cast<int>(ni.id);
					entry["parent_id"] = static_cast<int>(ni.parentId);
					entry["name"] = names[static_cast<size_t>(i)];
					entry["path"] = paths[static_cast<size_t>(i)];
					entry["type"] = godot::String(node_type_label(ni.type));
					entry["is_valid"] = static_cast<bool>(ni.isValid);
					result.append(entry);
				}
				return result;
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::get_node_cook_count(int node_id)
{
	return GodotHAPI::Util::Task::submit("Get node cook count", node_id,
			[node_id](HoudiniSessionManager *mgr) -> godot::Variant
			{
				if (node_id < 0)
				{
					return -1;
				}
				int count = -1;
				if (HoudiniApi::GetTotalCookCount(mgr->get_session(), static_cast<HAPI_NodeId>(node_id), HAPI_NODETYPE_ANY, HAPI_NODEFLAGS_ANY, true, &count) !=
						HAPI_RESULT_SUCCESS)
				{
					return -1;
				}
				return count;
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::get_display_geo_node_id(int node_id)
{
	return GodotHAPI::Util::Task::submit("Get display geo node id", node_id,
			[node_id](HoudiniSessionManager *mgr) -> godot::Variant
			{
				if (node_id < 0)
				{
					return -1;
				}
				HAPI_GeoInfo geo_info{};
				if (HoudiniApi::GetDisplayGeoInfo(mgr->get_session(), static_cast<HAPI_NodeId>(node_id), &geo_info) != HAPI_RESULT_SUCCESS)
				{
					return -1;
				}
				return static_cast<int>(geo_info.nodeId);
			});
}

godot::Ref<HoudiniTask> HoudiniViewportSync::profile_network(godot::String parent_path, bool recursive)
{
	return GodotHAPI::Util::Task::submit("Profile Houdini network", -1,
			[parent_path, recursive](HoudiniSessionManager *mgr) -> godot::Variant
			{
				godot::Array result;
				const HAPI_Session *session = mgr->get_session();

				HAPI_NodeId parent_id = -1;
				const godot::String effective_path = parent_path.is_empty() ? godot::String("/obj") : parent_path;
				const godot::CharString path_cs = effective_path.utf8();
				if (HoudiniApi::GetNodeFromPath(session, -1, path_cs.get_data(), &parent_id) != HAPI_RESULT_SUCCESS || parent_id < 0)
				{
					return result;
				}

				int count = 0;
				const HAPI_NodeTypeBits type_filter = HAPI_NODETYPE_OBJ | HAPI_NODETYPE_SOP | HAPI_NODETYPE_COP | HAPI_NODETYPE_COP2 | HAPI_NODETYPE_TOP;
				if (HoudiniApi::ComposeChildNodeList(session, parent_id, type_filter, HAPI_NODEFLAGS_ANY, recursive, &count) != HAPI_RESULT_SUCCESS || count <= 0)
				{
					return result;
				}

				std::vector<HAPI_NodeId> child_ids(static_cast<size_t>(count));
				if (HoudiniApi::GetComposedChildNodeList(session, parent_id, child_ids.data(), count) != HAPI_RESULT_SUCCESS)
				{
					return result;
				}

				std::vector<HAPI_NodeInfo> infos(static_cast<size_t>(count));
				std::vector<HAPI_StringHandle> name_handles(static_cast<size_t>(count), -1);
				std::vector<HAPI_StringHandle> path_handles(static_cast<size_t>(count), -1);
				std::vector<int> cook_counts(static_cast<size_t>(count), 0);
				std::vector<bool> valid(static_cast<size_t>(count), false);

				for (int i = 0; i < count; ++i)
				{
					const HAPI_NodeId nid = child_ids[static_cast<size_t>(i)];
					if (HoudiniApi::GetNodeInfo(session, nid, &infos[static_cast<size_t>(i)]) == HAPI_RESULT_SUCCESS)
					{
						valid[static_cast<size_t>(i)] = true;
						name_handles[static_cast<size_t>(i)] = infos[static_cast<size_t>(i)].nameSH;
						HoudiniApi::GetNodePath(session, nid, -1, &path_handles[static_cast<size_t>(i)]);
						int cc = infos[static_cast<size_t>(i)].totalCookCount;
						HoudiniApi::GetTotalCookCount(session, nid, HAPI_NODETYPE_ANY, HAPI_NODEFLAGS_ANY, false, &cc);
						cook_counts[static_cast<size_t>(i)] = cc;
					}
				}

				const std::vector<godot::String> names = GodotHAPI::Util::Hapi::get_strings_batch(session, name_handles.data(), count);
				const std::vector<godot::String> paths = GodotHAPI::Util::Hapi::get_strings_batch(session, path_handles.data(), count);

				for (int i = 0; i < count; ++i)
				{
					if (!valid[static_cast<size_t>(i)])
					{
						continue;
					}
					const HAPI_NodeInfo &ni = infos[static_cast<size_t>(i)];
					godot::PackedInt32Array upstream_ids;
					const int max_inputs = ni.inputCount < 16 ? ni.inputCount : 16;
					for (int inp = 0; inp < max_inputs; ++inp)
					{
						HAPI_NodeId in_id = -1;
						if (HoudiniApi::QueryNodeInput(session, ni.id, inp, &in_id) == HAPI_RESULT_SUCCESS && in_id >= 0)
						{
							upstream_ids.append(static_cast<int32_t>(in_id));
						}
					}

					godot::Dictionary entry;
					entry["id"] = static_cast<int>(ni.id);
					entry["parent_id"] = static_cast<int>(ni.parentId);
					entry["name"] = names[static_cast<size_t>(i)];
					entry["path"] = paths[static_cast<size_t>(i)];
					entry["type"] = godot::String(node_type_label(ni.type));
					entry["cook_count"] = cook_counts[static_cast<size_t>(i)];
					entry["input_count"] = ni.inputCount;
					entry["upstream_ids"] = upstream_ids;
					entry["is_valid"] = static_cast<bool>(ni.isValid);
					result.append(entry);
				}
				return result;
			});
}

void HoudiniViewportSync::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("get_houdini_viewport"), &HoudiniViewportSync::get_houdini_viewport);
	godot::ClassDB::bind_method(godot::D_METHOD("set_houdini_viewport", "pivot_position", "rotation", "offset"), &HoudiniViewportSync::set_houdini_viewport,
			DEFVAL(10.0f));
	godot::ClassDB::bind_method(godot::D_METHOD("resolve_node_path", "node_path", "parent_node_id"), &HoudiniViewportSync::resolve_node_path, DEFVAL(-1));
	godot::ClassDB::bind_method(godot::D_METHOD("get_node_path", "node_id", "relative_to_node_id"), &HoudiniViewportSync::get_node_path, DEFVAL(-1));
	godot::ClassDB::bind_method(godot::D_METHOD("list_scene_nodes", "parent_path", "recursive"), &HoudiniViewportSync::list_scene_nodes, DEFVAL("/obj"),
			DEFVAL(true));
	godot::ClassDB::bind_method(godot::D_METHOD("get_node_cook_count", "node_id"), &HoudiniViewportSync::get_node_cook_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_display_geo_node_id", "node_id"), &HoudiniViewportSync::get_display_geo_node_id);
	godot::ClassDB::bind_method(godot::D_METHOD("profile_network", "parent_path", "recursive"), &HoudiniViewportSync::profile_network, DEFVAL("/obj"), DEFVAL(true));
}

} // namespace GodotHAPI
