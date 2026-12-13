#include "fetch_curves.h"

#include "util/attrib/fetch_attribs.h"
#include "util/geo/geo_cache.h"
#include "util/log/log.h"

#include <algorithm>
#include <cstring>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::Array fetch_curves(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, const godot::PackedStringArray &read_prim_attribs,
		const godot::PackedStringArray &read_point_attribs, bool auto_cook)
{
	godot::Array curves;

	const HAPI_Session *session = session_mgr != nullptr ? session_mgr->get_session() : nullptr;
	if (session == nullptr || HoudiniApi::IsSessionValid(session) != HAPI_RESULT_SUCCESS)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Cannot get curve points: invalid session.");
		return curves;
	}

	std::shared_ptr<GeoCache> cache = GeoCache::acquire(session_mgr, node_id, auto_cook);
	if (!cache)
	{
		return curves;
	}
	const HAPI_GeoInfo &geo_info = cache->geo_info();

	// Read curve parts from the cache instead of re-querying GetPartInfo over IPC.
	std::vector<HAPI_PartInfo> curve_parts = cache->parts_of_type(HAPI_PARTTYPE_CURVE);
	std::sort(curve_parts.begin(), curve_parts.end(), [](const HAPI_PartInfo &a, const HAPI_PartInfo &b) { return a.id < b.id; });

	for (const HAPI_PartInfo &part_info : curve_parts)
	{
		HAPI_CurveInfo curve_info;
		if (HoudiniApi::GetCurveInfo(session, geo_info.nodeId, part_info.id, &curve_info) != HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Failed to read curve info for part id " + godot::String::num_int64(part_info.id));
			continue;
		}

		const int curve_count = curve_info.curveCount;
		if (curve_count <= 0)
		{
			continue;
		}

		// Bulk-fetch counts, orders, and knots ONCE per part instead of 3 IPC calls per curve.
		std::vector<int> curve_counts(static_cast<size_t>(curve_count), 0);
		if (HoudiniApi::GetCurveCounts(session, geo_info.nodeId, part_info.id, curve_counts.data(), 0, curve_count) != HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Failed to read curve counts for part id " + godot::String::num_int64(part_info.id));
			return curves;
		}

		std::vector<int> curve_orders(static_cast<size_t>(curve_count), curve_info.order);
		if (curve_info.hasKnots || curve_info.order <= 0)
		{
			if (HoudiniApi::GetCurveOrders(session, geo_info.nodeId, part_info.id, curve_orders.data(), 0, curve_count) != HAPI_RESULT_SUCCESS)
			{
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Failed to read curve orders for part id " + godot::String::num_int64(part_info.id));
				return curves;
			}
		}

		std::vector<float> all_knots;
		if (curve_info.hasKnots && curve_info.knotCount > 0)
		{
			all_knots.resize(static_cast<size_t>(curve_info.knotCount));
			if (HoudiniApi::GetCurveKnots(session, geo_info.nodeId, part_info.id, all_knots.data(), 0, curve_info.knotCount) != HAPI_RESULT_SUCCESS)
			{
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Failed to read curve knots for part id " + godot::String::num_int64(part_info.id));
				all_knots.clear();
			}
		}

		const godot::Array positions = cache->attribute(part_info, HAPI_ATTROWNER_POINT, "P");
		const godot::Array prim_attrib_pairs = cache->attribute_pairs(part_info, HAPI_ATTROWNER_PRIM, read_prim_attribs);
		const godot::Array point_attrib_pairs = cache->attribute_pairs(part_info, HAPI_ATTROWNER_POINT, read_point_attribs);

		int knot_offset = 0;
		int vert_offset = 0;

		for (int curve_idx = 0; curve_idx < curve_count; ++curve_idx)
		{
			const int num_verts = curve_counts[static_cast<size_t>(curve_idx)];
			const int order = curve_orders[static_cast<size_t>(curve_idx)];
			const int knot_len = num_verts + order;

			if (num_verts < order || vert_offset + num_verts > positions.size())
			{
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Invalid curve data for part id " + godot::String::num_int64(part_info.id) +
						": num verts " + godot::String::num_int64(num_verts) + " is less than order " + godot::String::num_int64(order));
				vert_offset += num_verts;
				knot_offset += knot_len;
				continue;
			}

			godot::PackedVector3Array curve_positions;
			curve_positions.resize(num_verts);
			godot::Vector3 *pos_dst = curve_positions.ptrw();
			for (int i = 0; i < num_verts; ++i)
			{
				pos_dst[i] = positions[vert_offset + i];
			}

			godot::Dictionary curve_data;
			curve_data["type"] = curve_info.curveType;
			curve_data["order"] = order;
			curve_data["positions"] = curve_positions;
			curve_data["prim_attribs"] = prim_attrib_pairs;
			curve_data["point_attribs"] = point_attrib_pairs;
			curve_data["is_closed"] = curve_info.isClosed;

			if (curve_info.hasKnots && !all_knots.empty() && knot_offset + knot_len <= static_cast<int>(all_knots.size()))
			{
				godot::PackedFloat32Array knots;
				knots.resize(knot_len);
				std::memcpy(knots.ptrw(), all_knots.data() + knot_offset, static_cast<size_t>(knot_len) * sizeof(float));
				curve_data["knots"] = knots;
			}

			knot_offset += knot_len;
			vert_offset += num_verts;
			curves.append(curve_data);
		}
	}

	return curves;
}
} // namespace Geo
} // namespace Util
} // namespace GodotHAPI
