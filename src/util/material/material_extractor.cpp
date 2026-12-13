#include "util/material/material_extractor.h"

#include "hapi/houdini_api.h"
#include "houdini_engine.h"
#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/parm/get_parms.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include <vector>

using GodotHAPI::Util::Task::fail;
using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::submit_failable;

namespace GodotHAPI
{
namespace
{
bool is_session_ready()
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	return api != nullptr && api->get_session_manager() != nullptr && api->get_session_manager()->is_session_active();
}
} // namespace

godot::Ref<HoudiniTask> HoudiniMaterialExtractor::get_face_material_ids(int asset_node_id, int part_id)
{
	if (!is_session_ready() || asset_node_id < 0)
	{
		return make_failed("Cannot query material IDs - invalid node or inactive session.", "Get face materials", asset_node_id);
	}

	return submit_failable("Get face materials", asset_node_id,
			[asset_node_id, part_id](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				godot::Dictionary out;
				out["ok"] = false;
				HAPI_Session *session = mgr->get_session();

				HAPI_GeoInfo geo_info{};
				if (HoudiniApi::GetDisplayGeoInfo(session, asset_node_id, &geo_info) != HAPI_RESULT_SUCCESS)
				{
					fail(task, "GetDisplayGeoInfo failed for material query.");
					return out;
				}
				HAPI_PartInfo part_info{};
				if (HoudiniApi::GetPartInfo(session, geo_info.nodeId, part_id, &part_info) != HAPI_RESULT_SUCCESS || part_info.faceCount <= 0)
				{
					return out;
				}

				std::vector<HAPI_NodeId> ids(static_cast<size_t>(part_info.faceCount), -1);
				HAPI_Bool all_same = false;
				if (HoudiniApi::GetMaterialNodeIdsOnFaces(
							session, geo_info.nodeId, part_id, &all_same, ids.data(), 0, part_info.faceCount) != HAPI_RESULT_SUCCESS)
				{
					fail(task, "GetMaterialNodeIdsOnFaces failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
					return out;
				}

				godot::PackedInt32Array packed;
				packed.resize(part_info.faceCount);
				int32_t *dst = packed.ptrw();
				for (int i = 0; i < part_info.faceCount; ++i)
				{
					dst[i] = static_cast<int32_t>(ids[static_cast<size_t>(i)]);
				}
				out["ok"] = true;
				out["are_all_same"] = static_cast<bool>(all_same);
				out["material_ids"] = packed;
				return out;
			});
}

godot::Ref<HoudiniTask> HoudiniMaterialExtractor::extract_material_info(int material_node_id)
{
	if (!is_session_ready() || material_node_id < 0)
	{
		return make_failed("Cannot extract material info - invalid material node or inactive session.", "Extract material info", material_node_id);
	}

	return submit_failable("Extract material info", material_node_id, [material_node_id](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		godot::Dictionary out;
		out["ok"] = false;
		out["node_id"] = material_node_id;
		HAPI_Session *session = mgr->get_session();

		HAPI_MaterialInfo mat_info{};
		if (HoudiniApi::GetMaterialInfo(session, material_node_id, &mat_info) != HAPI_RESULT_SUCCESS)
		{
			fail(task, "GetMaterialInfo failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
			return out;
		}

		out["ok"] = true;
		out["exists"] = static_cast<bool>(mat_info.exists);
		out["has_changed"] = static_cast<bool>(mat_info.hasChanged);
		if (mat_info.exists)
		{
			out["parms"] = GodotHAPI::Util::Parm::get_parm_dict(mgr, material_node_id);
		}
		return out;
	});
}

godot::Ref<HoudiniTask> HoudiniMaterialExtractor::extract_texture_image(
		int material_node_id, godot::String texture_parm_name, godot::String image_planes)
{
	if (!is_session_ready() || material_node_id < 0 || texture_parm_name.is_empty())
	{
		return make_failed("Cannot extract texture - invalid arguments or inactive session.", "Extract texture", material_node_id);
	}

	return submit_failable("Extract texture " + texture_parm_name, material_node_id,
			[material_node_id, texture_parm_name, image_planes](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				HAPI_Session *session = mgr->get_session();
				const godot::CharString parm_cs = texture_parm_name.utf8();
				HAPI_ParmId parm_id = -1;
				if (HoudiniApi::GetParmIdFromName(session, material_node_id, parm_cs.get_data(), &parm_id) != HAPI_RESULT_SUCCESS || parm_id < 0)
				{
					fail(task, "Texture parameter not found: " + texture_parm_name);
					return godot::Ref<godot::Image>();
				}

				if (HoudiniApi::RenderTextureToImage(session, material_node_id, parm_id) != HAPI_RESULT_SUCCESS)
				{
					fail(task, "RenderTextureToImage failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
					return godot::Ref<godot::Image>();
				}

				const godot::CharString planes_cs = image_planes.is_empty() ? godot::String("C A").utf8() : image_planes.utf8();
				int buffer_size = 0;
				if (HoudiniApi::ExtractImageToMemory(session, material_node_id, "PNG", planes_cs.get_data(), &buffer_size) != HAPI_RESULT_SUCCESS ||
						buffer_size <= 0)
				{
					// Retry with color-only plane "C" if alpha plane is absent.
					if (HoudiniApi::ExtractImageToMemory(session, material_node_id, "PNG", "C", &buffer_size) != HAPI_RESULT_SUCCESS ||
							buffer_size <= 0)
					{
						fail(task, "ExtractImageToMemory failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
						return godot::Ref<godot::Image>();
					}
				}

				godot::PackedByteArray bytes;
				bytes.resize(buffer_size);
				if (HoudiniApi::GetImageMemoryBuffer(
							session, material_node_id, reinterpret_cast<char *>(bytes.ptrw()), buffer_size) != HAPI_RESULT_SUCCESS)
				{
					fail(task, "GetImageMemoryBuffer failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
					return godot::Ref<godot::Image>();
				}

				godot::Ref<godot::Image> img;
				img.instantiate();
				if (img->load_png_from_buffer(bytes) != godot::OK)
				{
					fail(task, "Failed to decode extracted PNG texture buffer.");
					return godot::Ref<godot::Image>();
				}
				return img;
			});
}

void HoudiniMaterialExtractor::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("get_face_material_ids", "asset_node_id", "part_id"),
			&HoudiniMaterialExtractor::get_face_material_ids, DEFVAL(0));
	godot::ClassDB::bind_method(godot::D_METHOD("extract_material_info", "material_node_id"), &HoudiniMaterialExtractor::extract_material_info);
	godot::ClassDB::bind_method(godot::D_METHOD("extract_texture_image", "material_node_id", "texture_parm_name", "image_planes"),
			&HoudiniMaterialExtractor::extract_texture_image, DEFVAL("C A"));
}

} // namespace GodotHAPI
