#include "fetch_surfaces.h"

#include "util/attrib/fetch_attribs.h"
#include "util/geo/geo_cache.h"

#include <vector>
#include "util/geo/output.h"
#include "util/geo/part_selection.h"
#include "util/houdini_util.h"
#include "util/log/log.h"

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <unordered_map>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::Array convert_face_counts_to_array(const std::vector<int> &face_counts)
{
	godot::Array prims;
	prims.resize(static_cast<int>(face_counts.size()));
	int accumulated = 0;

	for (size_t i = 0; i < face_counts.size(); ++i)
	{
		const int count = face_counts[i];
		prims[static_cast<int>(i)] = godot::Vector2i(accumulated, count);
		accumulated += count;
	}

	return prims;
}

namespace
{
inline uint32_t float_bits_clean(float f)
{
	if (f == 0.0f)
	{
		f = 0.0f; // Normalize -0.0f to +0.0f so hashes match identically.
	}
	uint32_t bits = 0;
	std::memcpy(&bits, &f, sizeof(bits));
	return bits;
}

int variant_collection_size(const godot::Variant &v)
{
	switch (v.get_type())
	{
		case godot::Variant::PACKED_VECTOR3_ARRAY:
			return static_cast<int>(godot::PackedVector3Array(v).size());
		case godot::Variant::PACKED_VECTOR2_ARRAY:
			return static_cast<int>(godot::PackedVector2Array(v).size());
		case godot::Variant::PACKED_COLOR_ARRAY:
			return static_cast<int>(godot::PackedColorArray(v).size());
		case godot::Variant::PACKED_FLOAT32_ARRAY:
			return static_cast<int>(godot::PackedFloat32Array(v).size());
		case godot::Variant::PACKED_INT32_ARRAY:
			return static_cast<int>(godot::PackedInt32Array(v).size());
		case godot::Variant::PACKED_STRING_ARRAY:
			return static_cast<int>(godot::PackedStringArray(v).size());
		case godot::Variant::ARRAY:
			return static_cast<int>(godot::Array(v).size());
		default:
			return 0;
	}
}

godot::PackedVector2Array to_flipped_uv_packed(const godot::Variant &raw)
{
	godot::PackedVector2Array out;
	if (raw.get_type() == godot::Variant::PACKED_VECTOR2_ARRAY)
	{
		const godot::PackedVector2Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		const godot::Vector2 *r = src.ptr();
		godot::Vector2 *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			w[i] = godot::Vector2(r[i].x, 1.0f - r[i].y);
		}
	}
	else if (raw.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY)
	{
		const godot::PackedVector3Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		const godot::Vector3 *r = src.ptr();
		godot::Vector2 *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			w[i] = godot::Vector2(r[i].x, 1.0f - r[i].y);
		}
	}
	else if (raw.get_type() == godot::Variant::ARRAY)
	{
		const godot::Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		godot::Vector2 *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			const godot::Variant &val = src[i];
			if (val.get_type() == godot::Variant::VECTOR2)
			{
				const godot::Vector2 v = val;
				w[i] = godot::Vector2(v.x, 1.0f - v.y);
			}
			else if (val.get_type() == godot::Variant::VECTOR3)
			{
				const godot::Vector3 v = val;
				w[i] = godot::Vector2(v.x, 1.0f - v.y);
			}
			else
			{
				w[i] = godot::Vector2();
			}
		}
	}
	return out;
}

godot::PackedVector3Array invert_vector3_packed(const godot::Variant &raw)
{
	godot::PackedVector3Array out;
	if (raw.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY)
	{
		const godot::PackedVector3Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		const godot::Vector3 *r = src.ptr();
		godot::Vector3 *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			w[i] = -r[i];
		}
	}
	else if (raw.get_type() == godot::Variant::ARRAY)
	{
		const godot::Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		godot::Vector3 *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			const godot::Vector3 v = src[i];
			w[i] = -v;
		}
	}
	return out;
}

godot::PackedColorArray to_color_packed(const godot::Variant &raw)
{
	if (raw.get_type() == godot::Variant::PACKED_COLOR_ARRAY)
	{
		return raw;
	}
	godot::PackedColorArray out;
	if (raw.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY)
	{
		const godot::PackedVector3Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		const godot::Vector3 *r = src.ptr();
		godot::Color *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			w[i] = godot::Color(r[i].x, r[i].y, r[i].z, 1.0f);
		}
	}
	else if (raw.get_type() == godot::Variant::ARRAY)
	{
		const godot::Array src = raw;
		const int n = static_cast<int>(src.size());
		out.resize(n);
		godot::Color *w = out.ptrw();
		for (int i = 0; i < n; ++i)
		{
			const godot::Variant &val = src[i];
			if (val.get_type() == godot::Variant::COLOR)
			{
				w[i] = val;
			}
			else if (val.get_type() == godot::Variant::VECTOR4)
			{
				const godot::Vector4 vec = val;
				w[i] = godot::Color(vec.x, vec.y, vec.z, vec.w);
			}
			else
			{
				const godot::Vector3 vec = val;
				w[i] = godot::Color(vec.x, vec.y, vec.z, 1.0f);
			}
		}
	}
	return out;
}

template <typename PackedT, typename ElemT>
PackedT gather_packed_elements(const PackedT &src, const std::vector<int> &indices)
{
	const int out_count = static_cast<int>(indices.size());
	const int src_size = static_cast<int>(src.size());
	PackedT dst;
	dst.resize(out_count);
	const ElemT *r = src.ptr();
	ElemT *w = dst.ptrw();
	for (int i = 0; i < out_count; ++i)
	{
		const int src_i = indices[static_cast<size_t>(i)];
		w[i] = (src_i >= 0 && src_i < src_size) ? r[src_i] : ElemT();
	}
	return dst;
}

godot::Variant gather_variant_by_indices(const godot::Variant &src, const std::vector<int> &indices)
{
	const int src_size = variant_collection_size(src);
	if (src_size <= 0)
	{
		return src;
	}
	switch (src.get_type())
	{
		case godot::Variant::PACKED_VECTOR3_ARRAY:
			return gather_packed_elements<godot::PackedVector3Array, godot::Vector3>(src, indices);
		case godot::Variant::PACKED_VECTOR2_ARRAY:
			return gather_packed_elements<godot::PackedVector2Array, godot::Vector2>(src, indices);
		case godot::Variant::PACKED_COLOR_ARRAY:
			return gather_packed_elements<godot::PackedColorArray, godot::Color>(src, indices);
		case godot::Variant::PACKED_FLOAT32_ARRAY:
			return gather_packed_elements<godot::PackedFloat32Array, float>(src, indices);
		case godot::Variant::PACKED_INT32_ARRAY:
			return gather_packed_elements<godot::PackedInt32Array, int32_t>(src, indices);
		case godot::Variant::PACKED_STRING_ARRAY:
		{
			const godot::PackedStringArray p = src;
			const int out_count = static_cast<int>(indices.size());
			godot::PackedStringArray dst;
			dst.resize(out_count);
			for (int i = 0; i < out_count; ++i)
			{
				const int src_i = indices[static_cast<size_t>(i)];
				dst.set(i, (src_i >= 0 && src_i < src_size) ? p[src_i] : godot::String());
			}
			return dst;
		}
		case godot::Variant::ARRAY:
		{
			const godot::Array orig = src;
			const int out_count = static_cast<int>(indices.size());
			godot::Array dst;
			dst.resize(out_count);
			for (int i = 0; i < out_count; ++i)
			{
				const int src_i = indices[static_cast<size_t>(i)];
				dst[i] = (src_i >= 0 && src_i < src_size) ? orig[src_i] : godot::Variant();
			}
			return dst;
		}
		default:
			return src;
	}
}

inline void hash_variant_append(std::vector<uint32_t> &key, const godot::Variant &val)
{
	switch (val.get_type())
	{
		case godot::Variant::VECTOR2:
		{
			const godot::Vector2 v = val;
			key.push_back(float_bits_clean(v.x));
			key.push_back(float_bits_clean(v.y));
			break;
		}
		case godot::Variant::VECTOR3:
		{
			const godot::Vector3 v = val;
			key.push_back(float_bits_clean(v.x));
			key.push_back(float_bits_clean(v.y));
			key.push_back(float_bits_clean(v.z));
			break;
		}
		case godot::Variant::VECTOR4:
		{
			const godot::Vector4 v = val;
			key.push_back(float_bits_clean(v.x));
			key.push_back(float_bits_clean(v.y));
			key.push_back(float_bits_clean(v.z));
			key.push_back(float_bits_clean(v.w));
			break;
		}
		case godot::Variant::COLOR:
		{
			const godot::Color c = val;
			key.push_back(float_bits_clean(c.r));
			key.push_back(float_bits_clean(c.g));
			key.push_back(float_bits_clean(c.b));
			key.push_back(float_bits_clean(c.a));
			break;
		}
		case godot::Variant::FLOAT:
			key.push_back(float_bits_clean(static_cast<float>(val)));
			break;
		case godot::Variant::INT:
			key.push_back(static_cast<uint32_t>(static_cast<int>(val)));
			break;
		default:
			key.push_back(static_cast<uint32_t>(val.hash()));
			break;
	}
}

struct SplitVertexKey
{
	std::vector<uint32_t> words;
	bool operator==(const SplitVertexKey &other) const { return words == other.words; }
};

struct SplitVertexKeyHash
{
	size_t operator()(const SplitVertexKey &k) const noexcept
	{
		size_t h = 1469598103934665603ULL;
		for (uint32_t w : k.words)
		{
			h ^= static_cast<size_t>(w);
			h *= 1099511628211ULL;
		}
		return h;
	}
};

struct PackedAttrSource
{
	godot::String out_key;
	godot::Variant values;
	int count = 0;
	bool is_vertex = false;

	// Fast typed views populated once before the vertex-seam loop (zero Variant alloc per vertex).
	godot::PackedVector3Array v3_view;
	godot::PackedVector2Array v2_view;
	godot::PackedColorArray col_view;
	godot::PackedFloat32Array f32_view;
	godot::PackedInt32Array i32_view;
	godot::Array arr_view;
	godot::Variant::Type type = godot::Variant::NIL;

	void prepare_view()
	{
		type = values.get_type();
		count = variant_collection_size(values);
		switch (type)
		{
			case godot::Variant::PACKED_VECTOR3_ARRAY:
				v3_view = values;
				break;
			case godot::Variant::PACKED_VECTOR2_ARRAY:
				v2_view = values;
				break;
			case godot::Variant::PACKED_COLOR_ARRAY:
				col_view = values;
				break;
			case godot::Variant::PACKED_FLOAT32_ARRAY:
				f32_view = values;
				break;
			case godot::Variant::PACKED_INT32_ARRAY:
				i32_view = values;
				break;
			case godot::Variant::ARRAY:
				arr_view = values;
				break;
			default:
				break;
		}
	}

	inline void hash_at(std::vector<uint32_t> &key, int idx) const
	{
		if (idx < 0 || idx >= count)
		{
			return;
		}
		switch (type)
		{
			case godot::Variant::PACKED_VECTOR3_ARRAY:
			{
				const godot::Vector3 &v = v3_view.ptr()[idx];
				key.push_back(float_bits_clean(v.x));
				key.push_back(float_bits_clean(v.y));
				key.push_back(float_bits_clean(v.z));
				break;
			}
			case godot::Variant::PACKED_VECTOR2_ARRAY:
			{
				const godot::Vector2 &v = v2_view.ptr()[idx];
				key.push_back(float_bits_clean(v.x));
				key.push_back(float_bits_clean(v.y));
				break;
			}
			case godot::Variant::PACKED_COLOR_ARRAY:
			{
				const godot::Color &c = col_view.ptr()[idx];
				key.push_back(float_bits_clean(c.r));
				key.push_back(float_bits_clean(c.g));
				key.push_back(float_bits_clean(c.b));
				key.push_back(float_bits_clean(c.a));
				break;
			}
			case godot::Variant::PACKED_FLOAT32_ARRAY:
				key.push_back(float_bits_clean(f32_view.ptr()[idx]));
				break;
			case godot::Variant::PACKED_INT32_ARRAY:
				key.push_back(static_cast<uint32_t>(i32_view.ptr()[idx]));
				break;
			case godot::Variant::ARRAY:
				hash_variant_append(key, arr_view[idx]);
				break;
			default:
				break;
		}
	}
};
} // namespace

bool prepare_surface_data_for_part(GeoCache &cache, const HAPI_PartInfo &part, const godot::PackedStringArray &point_attribs, godot::Array &out_prims,
		godot::Array &out_vertex_point_indices, godot::Dictionary &out_point_attrs)
{
	if (part.type != HAPI_PARTTYPE_MESH || part.faceCount <= 0)
	{
		return false;
	}

	const HAPI_Session *session = cache.session();
	const HAPI_GeoInfo &geo_info = cache.geo_info();

	std::vector<int> face_counts(part.faceCount);
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::GetFaceCounts(session, geo_info.nodeId, part.id, face_counts.data(), 0, part.faceCount), false);
	std::vector<int> vertex_point_indices(part.vertexCount);
	HOUDINI_CHECK_ERROR_RETURN(HoudiniApi::GetVertexList(session, geo_info.nodeId, part.id, vertex_point_indices.data(), 0, part.vertexCount), false);

	out_prims = convert_face_counts_to_array(face_counts);

	const godot::PackedStringArray vertex_attr_names = cache.attribute_names(part, HAPI_ATTROWNER_VERTEX);
	const godot::Variant point_positions = cache.attribute_packed(part, HAPI_ATTROWNER_POINT, "P");

	std::vector<PackedAttrSource> attr_sources;
	bool has_any_vertex_attr = false;

	auto transform_attr = [](const godot::Variant &raw, bool flip_uv, bool invert_v3, bool as_color) -> godot::Variant {
		if (raw.get_type() == godot::Variant::NIL)
		{
			return godot::Variant();
		}
		if (flip_uv)
		{
			return to_flipped_uv_packed(raw);
		}
		if (invert_v3)
		{
			return invert_vector3_packed(raw);
		}
		if (as_color)
		{
			return to_color_packed(raw);
		}
		return raw;
	};

	auto load_attr_with_vertex_fallback = [&](const godot::String &out_key, const godot::String &hapi_name, bool flip_uv, bool invert_v3, bool as_color) {
		PackedAttrSource src;
		src.out_key = out_key;
		if (vertex_attr_names.has(hapi_name))
		{
			const godot::Variant raw = cache.attribute_packed(part, HAPI_ATTROWNER_VERTEX, hapi_name);
			if (variant_collection_size(raw) == part.vertexCount && part.vertexCount > 0)
			{
				src.values = transform_attr(raw, flip_uv, invert_v3, as_color);
				src.is_vertex = true;
				src.prepare_view();
				has_any_vertex_attr = true;
				attr_sources.push_back(std::move(src));
				return;
			}
		}
		const godot::Variant raw = cache.attribute_packed(part, HAPI_ATTROWNER_POINT, hapi_name);
		if (variant_collection_size(raw) > 0)
		{
			src.values = transform_attr(raw, flip_uv, invert_v3, as_color);
			src.is_vertex = false;
			src.prepare_view();
			attr_sources.push_back(std::move(src));
		}
	};

	for (int i = 0; i < point_attribs.size(); i++)
	{
		const godot::String name = point_attribs[i];
		if (name == "uv" || name == "uv2")
		{
			load_attr_with_vertex_fallback(name, name, true, false, false);
		}
		else if (name == "Cd")
		{
			load_attr_with_vertex_fallback("Cd", "Cd", false, false, true);
		}
		else if (name == "tangents")
		{
			load_attr_with_vertex_fallback("tangentu", "tangentu", false, false, false);
			load_attr_with_vertex_fallback("tangentv", "tangentv", false, true, false);
		}
		else
		{
			load_attr_with_vertex_fallback(name, name, false, false, false);
		}
	}

	out_vertex_point_indices = godot::Array();
	out_vertex_point_indices.resize(static_cast<int>(vertex_point_indices.size()));
	out_point_attrs = godot::Dictionary();

	if (!has_any_vertex_attr)
	{
		// Zero-boxing point-only fast path: Packed*Array buffers pass straight through.
		for (size_t i = 0; i < vertex_point_indices.size(); i++)
		{
			out_vertex_point_indices[static_cast<int>(i)] = vertex_point_indices[i];
		}
		out_point_attrs["P"] = point_positions;
		for (const PackedAttrSource &src : attr_sources)
		{
			out_point_attrs[src.out_key] = src.values;
		}
		return true;
	}

	// Zero-boxing vertex-seam point splitting: split shared points wherever vertex-level
	// attributes (hard-edge N, UV/UV2 seams, Cd, tangents) differ, welding identical corners.
	std::unordered_map<SplitVertexKey, int, SplitVertexKeyHash> dedup_map;
	dedup_map.reserve(static_cast<size_t>(part.vertexCount));
	std::vector<int> split_orig_point;
	std::vector<int> split_orig_vertex;
	split_orig_point.reserve(static_cast<size_t>(part.vertexCount));
	split_orig_vertex.reserve(static_cast<size_t>(part.vertexCount));

	for (int v = 0; v < part.vertexCount; ++v)
	{
		const int orig_pt = vertex_point_indices[static_cast<size_t>(v)];
		SplitVertexKey key;
		key.words.reserve(1 + attr_sources.size() * 4);
		key.words.push_back(static_cast<uint32_t>(orig_pt));
		for (const PackedAttrSource &src : attr_sources)
		{
			if (src.is_vertex)
			{
				src.hash_at(key.words, v);
			}
		}

		auto it = dedup_map.find(key);
		int split_idx = -1;
		if (it != dedup_map.end())
		{
			split_idx = it->second;
		}
		else
		{
			split_idx = static_cast<int>(split_orig_point.size());
			dedup_map.emplace(std::move(key), split_idx);
			split_orig_point.push_back(orig_pt);
			split_orig_vertex.push_back(v);
		}
		out_vertex_point_indices[v] = split_idx;
	}

	out_point_attrs["P"] = gather_variant_by_indices(point_positions, split_orig_point);
	for (const PackedAttrSource &src : attr_sources)
	{
		out_point_attrs[src.out_key] = gather_variant_by_indices(src.values, src.is_vertex ? split_orig_vertex : split_orig_point);
	}

	return true;
}

bool prepare_surface_data(GeoCache &cache, const godot::PackedStringArray &point_attribs, HAPI_PartInfo &out_part, godot::Array &out_prims,
		godot::Array &out_vertex_point_indices, godot::Dictionary &out_point_attrs)
{
	const std::vector<HAPI_PartInfo> meshes = cache.mesh_parts();
	if (meshes.empty())
	{
		if (cache.parts_of_type(HAPI_PARTTYPE_MESH).empty())
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Requested mesh(HAPI_PARTTYPE_MESH) but no mesh part was found.");
		}
		return false;
	}

	out_part = meshes[0];
	return prepare_surface_data_for_part(cache, out_part, point_attribs, out_prims, out_vertex_point_indices, out_point_attrs);
}

godot::Dictionary fetch_surfaces(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id, godot::Ref<godot::Resource> fetch_surfaces_config, bool auto_cook)
{
	GodotHAPI::Util::Log::line();
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::OUTPUT, "Fetching Surface Dictionary");
	HAPI_Result session_valid = HoudiniApi::IsSessionValid(session_mgr->get_session());
	if (session_valid != HAPI_RESULT_SUCCESS)
	{
		return godot::Dictionary();
	}
	bool normal = fetch_surfaces_config->get("normal");
	bool color = fetch_surfaces_config->get("color");

	bool uv = fetch_surfaces_config->get("uv");
	bool uv2 = fetch_surfaces_config->get("uv2");

	bool tangents = fetch_surfaces_config->get("tangents");

	godot::PackedStringArray read_attribs = fetch_surfaces_config->get("read_attribs");
	godot::PackedStringArray filter_attribs = fetch_surfaces_config->get("filter_attribs");
	godot::Array filter_attrib_values = fetch_surfaces_config->get("filter_attrib_values");
	godot::PackedStringArray split_attribs = fetch_surfaces_config->get("split_attribs");

	// Shared with every other output of this cook, so attributes several of them
	// want only cross the connection once.
	std::shared_ptr<GeoCache> cache = GeoCache::acquire(session_mgr, node_id, auto_cook);
	if (!cache)
	{
		return godot::Dictionary();
	}

	godot::PackedStringArray point_attribs;
	if (normal)
	{
		point_attribs.append("N");
	}
	if (color)
	{
		point_attribs.append("Cd");
	}
	if (uv)
	{
		point_attribs.append("uv");
	}
	if (uv2)
	{
		point_attribs.append("uv2");
	}
	if (tangents)
	{
		point_attribs.append("tangents");
	}

	HAPI_PartInfo mesh_part_info{};
	godot::Array prims;
	godot::Array vt_pt_indices;
	godot::Dictionary point_attrs;
	if (!prepare_surface_data(*cache, point_attribs, mesh_part_info, prims, vt_pt_indices, point_attrs))
	{
		return godot::Dictionary();
	}

	// get read, split and filter attrs
	godot::Dictionary read_attribs_dict;
	godot::Dictionary filter_attribs_dict;
	godot::Dictionary split_attribs_dict;
	godot::Dictionary prim_attr_cache;
	godot::Dictionary seen_prim_attrs;
	godot::Array unique_prim_attrs;

	for (int i = 0; i < read_attribs.size(); i++)
	{
		godot::String attr_name = read_attribs[i];
		if (!seen_prim_attrs.has(attr_name))
		{
			seen_prim_attrs[attr_name] = true;
			unique_prim_attrs.append(attr_name);
		}
	}
	for (int i = 0; i < filter_attribs.size(); i++)
	{
		godot::String attr_name = filter_attribs[i];
		if (!seen_prim_attrs.has(attr_name))
		{
			seen_prim_attrs[attr_name] = true;
			unique_prim_attrs.append(attr_name);
		}
	}
	for (int i = 0; i < split_attribs.size(); i++)
	{
		godot::String attr_name = split_attribs[i];
		if (!seen_prim_attrs.has(attr_name))
		{
			seen_prim_attrs[attr_name] = true;
			unique_prim_attrs.append(attr_name);
		}
	}

	for (int i = 0; i < unique_prim_attrs.size(); i++)
	{
		godot::String attr_name = unique_prim_attrs[i];
		prim_attr_cache[attr_name] = cache->attribute(mesh_part_info, HAPI_ATTROWNER_PRIM, attr_name);
	}

	for (int i = 0; i < read_attribs.size(); i++)
	{
		godot::String attr_name = read_attribs[i];
		read_attribs_dict[attr_name] = prim_attr_cache[attr_name];
	}
	for (int i = 0; i < filter_attribs.size(); i++)
	{
		godot::String attr_name = filter_attribs[i];
		filter_attribs_dict[attr_name] = prim_attr_cache[attr_name];
	}
	for (int i = 0; i < split_attribs.size(); i++)
	{
		godot::String attr_name = split_attribs[i];
		split_attribs_dict[attr_name] = prim_attr_cache[attr_name];
	}

	// filter prims
	godot::Array filtered_prims;

	for (int i = 0; i < prims.size(); i++)
	{
		bool matches_all = true;

		for (int j = 0; j < filter_attribs.size(); j++)
		{
			godot::Array values = filter_attribs_dict[filter_attribs[j]];
			godot::Variant attr_value = values[i];
			if (attr_value != filter_attrib_values[j])
			{
				matches_all = false;
				break;
			}
		}

		if (matches_all)
		{
			filtered_prims.append(prims[i]);
		}
	}

	godot::Array int_ids;
	for (int i = 0; i < filtered_prims.size(); i++)
	{
		int_ids.append(i);
	}

	godot::Dictionary split_prim_dictionary = GodotHAPI::Util::Geo::build_nested_dictionary(split_attribs, split_attribs_dict, int_ids, read_attribs_dict, 0);

	modify_base_entries(split_prim_dictionary, vt_pt_indices, point_attrs, filtered_prims);
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::OUTPUT, "Finished fetching surfaces");
	GodotHAPI::Util::Log::line();
	return split_prim_dictionary;
}

void modify_base_entries(
		godot::Dictionary &nested_dict, const godot::Array &vertex_point_indices, const godot::Dictionary &point_attrs, const godot::Array &filtered_prims)
{
	// Check if we are at the base level by looking for the "ids" key
	if (nested_dict.has("ids"))
	{
		// godot::Array id_arr = nested_dict["ids"];
		godot::Array int_ids = nested_dict["ids"];
		godot::Array id_arr;
		for (int i = 0; i < int_ids.size(); i++)
		{
			id_arr.append(filtered_prims[int_ids[i]]);
		}

		godot::Dictionary filtered_point_attrs = point_attrs;

		// Each group gets its own mapping and applies it only to its own vertices.
		// Nothing shared is rewritten, so groups cannot disturb each other even when
		// they share points, and no group walks the whole mesh's vertex list.
		const godot::PackedInt32Array index_mapping = filter_and_update_dictionary(filtered_point_attrs, id_arr, vertex_point_indices);
		godot::Array surface_array;
		surface_array.resize(godot::Mesh::ARRAY_MAX);

		// Zero-boxing direct Packed*Array assignment for vertex channels.
		const godot::Variant p_var = filtered_point_attrs["P"];
		surface_array[godot::Mesh::ARRAY_VERTEX] =
				p_var.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY ? godot::PackedVector3Array(p_var) : godot::PackedVector3Array(godot::Array(p_var));

		if (filtered_point_attrs.has("N"))
		{
			const godot::Variant n_var = filtered_point_attrs["N"];
			if (variant_collection_size(n_var) > 0)
			{
				surface_array[godot::Mesh::ARRAY_NORMAL] =
						n_var.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY ? godot::PackedVector3Array(n_var) : godot::PackedVector3Array(godot::Array(n_var));
			}
		}
		if (filtered_point_attrs.has("Cd"))
		{
			const godot::Variant cd_var = filtered_point_attrs["Cd"];
			if (variant_collection_size(cd_var) > 0)
			{
				surface_array[godot::Mesh::ARRAY_COLOR] = to_color_packed(cd_var);
			}
		}
		if (filtered_point_attrs.has("uv"))
		{
			const godot::Variant uv_var = filtered_point_attrs["uv"];
			if (variant_collection_size(uv_var) > 0)
			{
				if (uv_var.get_type() == godot::Variant::PACKED_VECTOR2_ARRAY)
				{
					surface_array[godot::Mesh::ARRAY_TEX_UV] = godot::PackedVector2Array(uv_var);
				}
				else
				{
					godot::Array uv_attr = uv_var;
					const int uv_count = uv_attr.size();
					godot::PackedVector2Array packed_uv;
					packed_uv.resize(uv_count);
					godot::Vector2 *dst = packed_uv.ptrw();
					for (int i = 0; i < uv_count; ++i)
					{
						const godot::Variant &val = uv_attr[i];
						dst[i] = val.get_type() == godot::Variant::VECTOR2 ? godot::Vector2(val) : godot::Vector2(godot::Vector3(val).x, godot::Vector3(val).y);
					}
					surface_array[godot::Mesh::ARRAY_TEX_UV] = packed_uv;
				}
			}
		}
		if (filtered_point_attrs.has("uv2"))
		{
			const godot::Variant uv2_var = filtered_point_attrs["uv2"];
			if (variant_collection_size(uv2_var) > 0)
			{
				if (uv2_var.get_type() == godot::Variant::PACKED_VECTOR2_ARRAY)
				{
					surface_array[godot::Mesh::ARRAY_TEX_UV2] = godot::PackedVector2Array(uv2_var);
				}
				else
				{
					godot::Array uv2_attr = uv2_var;
					const int uv2_count = uv2_attr.size();
					godot::PackedVector2Array packed_uv2;
					packed_uv2.resize(uv2_count);
					godot::Vector2 *dst = packed_uv2.ptrw();
					for (int i = 0; i < uv2_count; ++i)
					{
						const godot::Variant &val = uv2_attr[i];
						dst[i] = val.get_type() == godot::Variant::VECTOR2 ? godot::Vector2(val) : godot::Vector2(godot::Vector3(val).x, godot::Vector3(val).y);
					}
					surface_array[godot::Mesh::ARRAY_TEX_UV2] = packed_uv2;
				}
			}
		}
		// Tangent calculation (zero-boxing raw Vector3 pointer loop)
		if (filtered_point_attrs.has("tangentu") && filtered_point_attrs.has("tangentv") && filtered_point_attrs.has("N"))
		{
			const godot::Variant tu_var = filtered_point_attrs["tangentu"];
			const godot::Variant tv_var = filtered_point_attrs["tangentv"];
			const godot::Variant n_var = filtered_point_attrs["N"];

			const godot::PackedVector3Array tu_packed =
					tu_var.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY ? godot::PackedVector3Array(tu_var) : godot::PackedVector3Array(godot::Array(tu_var));
			const godot::PackedVector3Array tv_packed =
					tv_var.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY ? godot::PackedVector3Array(tv_var) : godot::PackedVector3Array(godot::Array(tv_var));
			const godot::PackedVector3Array n_packed =
					n_var.get_type() == godot::Variant::PACKED_VECTOR3_ARRAY ? godot::PackedVector3Array(n_var) : godot::PackedVector3Array(godot::Array(n_var));

			const int vertex_count = static_cast<int>(tu_packed.size());
			if (vertex_count > 0 && static_cast<int>(tv_packed.size()) == vertex_count && static_cast<int>(n_packed.size()) == vertex_count)
			{
				godot::PackedFloat32Array tangent_array;
				tangent_array.resize(vertex_count * 4);
				float *dst = tangent_array.ptrw();
				const godot::Vector3 *tu = tu_packed.ptr();
				const godot::Vector3 *tv = tv_packed.ptr();
				const godot::Vector3 *nv = n_packed.ptr();

				for (int i = 0; i < vertex_count; ++i)
				{
					const godot::Vector3 expected_bitangent = nv[i].cross(tu[i]).normalized();
					const float bitangent_sign = expected_bitangent.dot(tv[i]) >= 0.0f ? 1.0f : -1.0f;
					const int idx = i * 4;
					dst[idx + 0] = tu[i].x;
					dst[idx + 1] = tu[i].y;
					dst[idx + 2] = tu[i].z;
					dst[idx + 3] = bitangent_sign;
				}
				surface_array[godot::Mesh::ARRAY_TANGENT] = tangent_array;
			}
			else if (vertex_count > 0)
			{
				GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::OUTPUT, "Tangent arrays and normal array size mismatch!");
			}
		}

		// Precompute exact triangle index count and write directly via ptrw().
		int total_indices = 0;
		for (int i = 0; i < id_arr.size(); i++)
		{
			const godot::Vector2i id_range = id_arr[i];
			total_indices += id_range.y;
		}

		godot::PackedInt32Array indices;
		indices.resize(total_indices);
		int32_t *idx_dst = indices.ptrw();
		const int32_t *map_ptr = index_mapping.ptr();
		const int map_size = static_cast<int>(index_mapping.size());
		int write_pos = 0;

		for (int i = 0; i < id_arr.size(); i++)
		{
			const godot::Vector2i id_range = id_arr[i];
			const int start = id_range.x;
			for (int j = 0; j < id_range.y; j++)
			{
				const int old_index = vertex_point_indices[start + j];
				const int new_index = (old_index >= 0 && old_index < map_size) ? map_ptr[old_index] : -1;
				idx_dst[write_pos++] = new_index >= 0 ? new_index : old_index;
			}
		}

		surface_array[godot::Mesh::ARRAY_INDEX] = indices;

		nested_dict["surface_array"] = surface_array;

		return;
	}

	// Otherwise, recurse into each nested dictionary
	godot::Array keys = nested_dict.keys();
	for (int i = 0; i < keys.size(); i++)
	{
		godot::Variant key = keys[i];
		godot::Dictionary child_dict = nested_dict[key];

		// Recurse into the child dictionary
		modify_base_entries(child_dict, vertex_point_indices, point_attrs, filtered_prims);

		// Assign the modified dictionary back to the parent (in case it was
		// modified)
		nested_dict[key] = child_dict;
	}
}

godot::PackedInt32Array filter_and_update_dictionary(
		godot::Dictionary &point_attrs, const godot::Array &id_arr, const godot::Array &vertex_point_indices)
{
	godot::Array keys = point_attrs.keys();
	if (keys.is_empty())
	{
		return godot::PackedInt32Array();
	}
	const int point_count = variant_collection_size(point_attrs.has("P") ? point_attrs["P"] : point_attrs[keys[0]]);

	// Step 1: Mark which points this group's primitives use.
	std::vector<uint8_t> is_index_used(static_cast<size_t>(point_count), 0);

	for (int i = 0; i < id_arr.size(); ++i)
	{
		const godot::Vector2i range = id_arr[i];
		const int start = range.x;
		const int length = range.y;

		for (int j = start; j < start + length; ++j)
		{
			const int vertex_index = vertex_point_indices[j];
			if (vertex_index >= 0 && vertex_index < point_count)
			{
				is_index_used[static_cast<size_t>(vertex_index)] = 1;
			}
		}
	}

	// Step 2: Compact old -> new indices and collect the ordered list of used points.
	godot::PackedInt32Array index_mapping;
	index_mapping.resize(point_count);
	int32_t *map_dst = index_mapping.ptrw();

	std::vector<int> used_points;
	used_points.reserve(static_cast<size_t>(point_count));
	for (int i = 0; i < point_count; ++i)
	{
		if (is_index_used[static_cast<size_t>(i)])
		{
			map_dst[i] = static_cast<int32_t>(used_points.size());
			used_points.push_back(i);
		}
		else
		{
			map_dst[i] = -1;
		}
	}

	// Step 3: Filter point_attrs via zero-boxing raw pointer gather (O(used) per attribute).
	godot::Dictionary filtered_point_attrs;
	for (int key_index = 0; key_index < keys.size(); ++key_index)
	{
		const godot::Variant key = keys[key_index];
		filtered_point_attrs[key] = gather_variant_by_indices(point_attrs[key], used_points);
	}

	point_attrs = filtered_point_attrs;
	return index_mapping;
}

} // namespace Geo
} // namespace Util
} // namespace GodotHAPI