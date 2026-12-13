#include "util/geo/fetch_instancers.h"

#include "hapi/houdini_api.h"
#include "houdini_engine.h"
#include "houdini_session_manager.h"
#include "util/geo/geo_cache.h"
#include "util/geo/geo_output.h"
#include "util/houdini_util.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/vector4.hpp>

#include <unordered_map>
#include <vector>

using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{
namespace
{
godot::Transform3D hapi_transform_to_godot(const HAPI_Transform &t)
{
	const godot::Vector3 pos(t.position[0], t.position[1], t.position[2]);
	godot::Quaternion q(t.rotationQuaternion[0], t.rotationQuaternion[1], t.rotationQuaternion[2], t.rotationQuaternion[3]);
	if (q.length_squared() < 1e-8f)
	{
		q = godot::Quaternion();
	}
	else
	{
		q.normalize();
	}
	const godot::Vector3 scale(t.scale[0], t.scale[1], t.scale[2]);
	godot::Basis basis(q);
	basis.scale_local(scale);
	return godot::Transform3D(basis, pos);
}

godot::PackedColorArray array_to_packed_colors(const godot::Array &arr)
{
	godot::PackedColorArray out;
	const int n = arr.size();
	if (n <= 0)
	{
		return out;
	}
	out.resize(n);
	godot::Color *dst = out.ptrw();
	for (int i = 0; i < n; ++i)
	{
		const godot::Variant &v = arr[i];
		if (v.get_type() == godot::Variant::COLOR)
		{
			dst[i] = v;
		}
		else if (v.get_type() == godot::Variant::VECTOR4)
		{
			const godot::Vector4 v4 = v;
			dst[i] = godot::Color(v4.x, v4.y, v4.z, v4.w);
		}
		else if (v.get_type() == godot::Variant::VECTOR3)
		{
			const godot::Vector3 v3 = v;
			dst[i] = godot::Color(v3.x, v3.y, v3.z, 1.0f);
		}
		else if (v.get_type() == godot::Variant::FLOAT || v.get_type() == godot::Variant::INT)
		{
			const float f = static_cast<float>(v);
			dst[i] = godot::Color(f, 0.0f, 0.0f, 1.0f);
		}
		else
		{
			dst[i] = godot::Color(1.0f, 1.0f, 1.0f, 1.0f);
		}
	}
	return out;
}
} // namespace

void HoudiniInstancerExtractor::set_hierarchy_instancing(bool enabled)
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr)
	{
		return;
	}
	HAPI_CookOptions *opts = api->get_session_manager()->get_cook_options();
	if (opts != nullptr)
	{
		opts->packedPrimInstancingMode = enabled ? HAPI_PACKEDPRIM_INSTANCING_MODE_HIERARCHY : HAPI_PACKEDPRIM_INSTANCING_MODE_FLAT;
	}
}

bool HoudiniInstancerExtractor::is_hierarchy_instancing() const
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr)
	{
		return false;
	}
	HAPI_CookOptions *opts = api->get_session_manager()->get_cook_options();
	return opts != nullptr && opts->packedPrimInstancingMode == HAPI_PACKEDPRIM_INSTANCING_MODE_HIERARCHY;
}

godot::Ref<HoudiniTask> HoudiniInstancerExtractor::extract_part_instancers(int asset_node_id, godot::PackedStringArray point_attribs)
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	if (api == nullptr || api->get_session_manager() == nullptr || !api->get_session_manager()->is_session_active() || asset_node_id < 0)
	{
		return make_failed("Cannot extract part instancers - invalid node or inactive session.", "Extract part instancers", asset_node_id);
	}

	if (point_attribs.is_empty())
	{
		point_attribs.append("N");
		point_attribs.append("Cd");
		point_attribs.append("uv");
	}

	return submit("Extract part instancers", asset_node_id, [asset_node_id, point_attribs](HoudiniSessionManager *mgr) -> godot::Variant {
		godot::Array results;
		std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = GodotHAPI::Util::Geo::GeoCache::acquire(mgr, asset_node_id, false);
		if (!cache)
		{
			return results;
		}

		const std::vector<HAPI_PartInfo> instancers = cache->instancer_parts();
		if (instancers.empty())
		{
			return results;
		}

		const HAPI_Session *session = cache->session();
		const HAPI_GeoInfo &geo_info = cache->geo_info();

		std::unordered_map<HAPI_PartId, HAPI_PartInfo> part_by_id;
		for (const HAPI_PartInfo &p : cache->parts())
		{
			part_by_id[p.id] = p;
		}

		for (const HAPI_PartInfo &inst_part : instancers)
		{
			if (inst_part.instancedPartCount <= 0 || inst_part.instanceCount <= 0)
			{
				continue;
			}

			std::vector<HAPI_PartId> instanced_ids(static_cast<size_t>(inst_part.instancedPartCount));
			if (HoudiniApi::GetInstancedPartIds(
						session, geo_info.nodeId, inst_part.id, instanced_ids.data(), 0, inst_part.instancedPartCount) != HAPI_RESULT_SUCCESS)
			{
				continue;
			}

			std::vector<HAPI_Transform> hapi_xforms(static_cast<size_t>(inst_part.instanceCount));
			if (HoudiniApi::GetInstancerPartTransforms(session, geo_info.nodeId, inst_part.id, HAPI_RSTORDER_DEFAULT, hapi_xforms.data(), 0,
						inst_part.instanceCount) != HAPI_RESULT_SUCCESS)
			{
				continue;
			}

			godot::Array xforms;
			xforms.resize(inst_part.instanceCount);
			for (int i = 0; i < inst_part.instanceCount; ++i)
			{
				xforms[i] = hapi_transform_to_godot(hapi_xforms[static_cast<size_t>(i)]);
			}

			godot::Array instanced_surfaces;
			for (HAPI_PartId pid : instanced_ids)
			{
				auto it = part_by_id.find(pid);
				if (it == part_by_id.end() || it->second.type != HAPI_PARTTYPE_MESH || it->second.faceCount <= 0)
				{
					continue;
				}
				godot::Ref<HoudiniSurfaceOutput> surf;
				surf.instantiate();
				if (surf->setup_part(cache, asset_node_id, it->second, point_attribs))
				{
					instanced_surfaces.append(surf);
				}
			}

			if (instanced_surfaces.is_empty())
			{
				continue;
			}

			godot::Dictionary entry;
			entry["part_id"] = static_cast<int>(inst_part.id);
			entry["instanced_surfaces"] = instanced_surfaces;
			entry["transforms"] = xforms;

			const godot::PackedStringArray inst_pt_attrs = cache->attribute_names(inst_part, HAPI_ATTROWNER_POINT);
			if (inst_pt_attrs.has("Cd"))
			{
				entry["colors"] = array_to_packed_colors(cache->attribute(inst_part, HAPI_ATTROWNER_POINT, "Cd"));
			}
			if (inst_pt_attrs.has("godot_custom_data"))
			{
				entry["custom_data"] = array_to_packed_colors(cache->attribute(inst_part, HAPI_ATTROWNER_POINT, "godot_custom_data"));
			}

			results.append(entry);
		}

		return results;
	});
}

void HoudiniInstancerExtractor::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("set_hierarchy_instancing", "enabled"), &HoudiniInstancerExtractor::set_hierarchy_instancing);
	godot::ClassDB::bind_method(godot::D_METHOD("is_hierarchy_instancing"), &HoudiniInstancerExtractor::is_hierarchy_instancing);
	godot::ClassDB::bind_method(godot::D_METHOD("extract_part_instancers", "asset_node_id", "point_attribs"),
			&HoudiniInstancerExtractor::extract_part_instancers, DEFVAL(godot::PackedStringArray()));
}

} // namespace GodotHAPI
