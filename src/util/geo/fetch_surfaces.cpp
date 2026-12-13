#include "fetch_surfaces.h"

#include "util/attrib/fetch_attribs.h"
#include "util/geo/geo_cache.h"

#include <vector>
#include "util/geo/output.h"
#include "util/geo/part_selection.h"
#include "util/hego_util.h"
#include "util/log/log.h"

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <unordered_map>

namespace HEGo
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

godot::Array flip_uv_v_axis(const godot::Array &uv_values)
{
	// Houdini UV origin is bottom-left; Godot UV origin is top-left.
	// Flip V so textures map correctly in Godot. Supports both Vector3 (uvw) and Vector2 (uv).
	godot::Array flipped;
	const int n = uv_values.size();
	flipped.resize(n);

	for (int i = 0; i < n; ++i)
	{
		const godot::Variant &val = uv_values[i];
		if (val.get_type() == godot::Variant::VECTOR2)
		{
			godot::Vector2 uv = val;
			uv.y = 1.0f - uv.y;
			flipped[i] = uv;
		}
		else if (val.get_type() == godot::Variant::VECTOR3)
		{
			godot::Vector3 uv = val;
			flipped[i] = godot::Vector2(uv.x, 1.0f - uv.y);
		}
		else
		{
			flipped[i] = godot::Vector2();
		}
	}

	return flipped;
}

godot::Array invert_vector3_array(const godot::Array &values)
{
	godot::Array inverted;
	inverted.resize(values.size());

	for (int i = 0; i < values.size(); ++i)
	{
		godot::Vector3 v = values[i];
		inverted[i] = -v;
	}

	return inverted;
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
	const godot::Array point_positions = cache.attribute(part, HAPI_ATTROWNER_POINT, "P");

	struct AttrSource
	{
		godot::String out_key;
		godot::Array values;
		bool is_vertex = false;
	};
	std::vector<AttrSource> attr_sources;
	bool has_any_vertex_attr = false;

	auto load_attr_with_vertex_fallback = [&](const godot::String &out_key, const godot::String &hapi_name, bool flip_uv, bool invert_v3) {
		AttrSource src;
		src.out_key = out_key;
		if (vertex_attr_names.has(hapi_name))
		{
			godot::Array raw = cache.attribute(part, HAPI_ATTROWNER_VERTEX, hapi_name);
			if (raw.size() == part.vertexCount && part.vertexCount > 0)
			{
				src.values = flip_uv ? flip_uv_v_axis(raw) : (invert_v3 ? invert_vector3_array(raw) : raw);
				src.is_vertex = true;
				has_any_vertex_attr = true;
				attr_sources.push_back(std::move(src));
				return;
			}
		}
		godot::Array raw = cache.attribute(part, HAPI_ATTROWNER_POINT, hapi_name);
		src.values = flip_uv ? flip_uv_v_axis(raw) : (invert_v3 ? invert_vector3_array(raw) : raw);
		src.is_vertex = false;
		attr_sources.push_back(std::move(src));
	};

	for (int i = 0; i < point_attribs.size(); i++)
	{
		const godot::String name = point_attribs[i];
		if (name == "uv" || name == "uv2")
		{
			load_attr_with_vertex_fallback(name, name, true, false);
		}
		else if (name == "tangents")
		{
			load_attr_with_vertex_fallback("tangentu", "tangentu", false, false);
			load_attr_with_vertex_fallback("tangentv", "tangentv", false, true);
		}
		else
		{
			load_attr_with_vertex_fallback(name, name, false, false);
		}
	}

	out_vertex_point_indices = godot::Array();
	out_vertex_point_indices.resize(static_cast<int>(vertex_point_indices.size()));
	out_point_attrs = godot::Dictionary();

	if (!has_any_vertex_attr)
	{
		// Zero-overhead point-only fast path: no vertex attributes present.
		for (size_t i = 0; i < vertex_point_indices.size(); i++)
		{
			out_vertex_point_indices[static_cast<int>(i)] = vertex_point_indices[i];
		}
		out_point_attrs["P"] = point_positions;
		for (const AttrSource &src : attr_sources)
		{
			out_point_attrs[src.out_key] = src.values;
		}
		return true;
	}

	// Vertex-seam point splitting: split shared points wherever vertex-level attributes
	// (hard-edge N, UV/UV2 seams, Cd, tangents) differ, while welding identical corners.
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
		for (const AttrSource &src : attr_sources)
		{
			if (src.is_vertex && v < src.values.size())
			{
				hash_variant_append(key.words, src.values[v]);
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

	const int split_count = static_cast<int>(split_orig_point.size());
	godot::Array split_P;
	split_P.resize(split_count);
	const int p_size = point_positions.size();
	for (int i = 0; i < split_count; ++i)
	{
		const int pt = split_orig_point[static_cast<size_t>(i)];
		split_P[i] = (pt >= 0 && pt < p_size) ? point_positions[pt] : godot::Vector3();
	}
	out_point_attrs["P"] = split_P;

	for (const AttrSource &src : attr_sources)
	{
		if (src.values.is_empty())
		{
			out_point_attrs[src.out_key] = godot::Array();
			continue;
		}
		godot::Array split_arr;
		split_arr.resize(split_count);
		const int src_size = src.values.size();
		if (src.is_vertex)
		{
			for (int i = 0; i < split_count; ++i)
			{
				const int v = split_orig_vertex[static_cast<size_t>(i)];
				split_arr[i] = (v >= 0 && v < src_size) ? src.values[v] : godot::Variant();
			}
		}
		else
		{
			for (int i = 0; i < split_count; ++i)
			{
				const int pt = split_orig_point[static_cast<size_t>(i)];
				split_arr[i] = (pt >= 0 && pt < src_size) ? src.values[pt] : godot::Variant();
			}
		}
		out_point_attrs[src.out_key] = split_arr;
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
			HEGo::Util::Log::error(HEGo::Util::Log::Category::OUTPUT, "Requested mesh(HAPI_PARTTYPE_MESH) but no mesh part was found.");
		}
		return false;
	}

	out_part = meshes[0];
	return prepare_surface_data_for_part(cache, out_part, point_attribs, out_prims, out_vertex_point_indices, out_point_attrs);
}

godot::Dictionary fetch_surfaces(HEGoSessionManager *session_mgr, HAPI_NodeId node_id, godot::Ref<godot::Resource> fetch_surfaces_config, bool auto_cook)
{
	HEGo::Util::Log::line();
	HEGo::Util::Log::debug(HEGo::Util::Log::Category::OUTPUT, "Fetching Surface Dictionary");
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

	godot::Dictionary split_prim_dictionary = HEGo::Util::Geo::build_nested_dictionary(split_attribs, split_attribs_dict, int_ids, read_attribs_dict, 0);

	modify_base_entries(split_prim_dictionary, vt_pt_indices, point_attrs, filtered_prims);
	HEGo::Util::Log::debug(HEGo::Util::Log::Category::OUTPUT, "Finished fetching surfaces");
	HEGo::Util::Log::line();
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
		surface_array[godot::Mesh::ARRAY_VERTEX] = godot::PackedVector3Array(filtered_point_attrs["P"]);
		if (filtered_point_attrs.has("N"))
		{
			godot::Array normal_attr = filtered_point_attrs["N"];
			if (normal_attr.size() > 0)
			{
				surface_array[godot::Mesh::ARRAY_NORMAL] = godot::PackedVector3Array(normal_attr);
			}
		}
		if (filtered_point_attrs.has("Cd"))
		{
			godot::Array color_attr = filtered_point_attrs["Cd"];
			const int color_count = color_attr.size();
			if (color_count > 0)
			{
				godot::PackedColorArray packed_colors;
				packed_colors.resize(color_count);
				godot::Color *dst = packed_colors.ptrw();
				for (int i = 0; i < color_count; i++)
				{
					const godot::Variant &val = color_attr[i];
					if (val.get_type() == godot::Variant::COLOR)
					{
						dst[i] = val;
					}
					else if (val.get_type() == godot::Variant::VECTOR4)
					{
						const godot::Vector4 vec = val;
						dst[i] = godot::Color(vec.x, vec.y, vec.z, vec.w);
					}
					else
					{
						const godot::Vector3 vec = val;
						dst[i] = godot::Color(vec.x, vec.y, vec.z);
					}
				}
				surface_array[godot::Mesh::ARRAY_COLOR] = packed_colors;
			}
		}
		if (filtered_point_attrs.has("uv"))
		{
			godot::Array uv_attr = filtered_point_attrs["uv"];
			const int uv_count = uv_attr.size();
			if (uv_count > 0)
			{
				godot::PackedVector2Array packed_uv;
				packed_uv.resize(uv_count);
				godot::Vector2 *dst = packed_uv.ptrw();
				for (int i = 0; i < uv_count; ++i)
				{
					const godot::Variant &val = uv_attr[i];
					if (val.get_type() == godot::Variant::VECTOR2)
					{
						dst[i] = val;
					}
					else
					{
						const godot::Vector3 v = val;
						dst[i] = godot::Vector2(v.x, v.y);
					}
				}
				surface_array[godot::Mesh::ARRAY_TEX_UV] = packed_uv;
			}
		}
		if (filtered_point_attrs.has("uv2"))
		{
			godot::Array uv2_attr = filtered_point_attrs["uv2"];
			const int uv2_count = uv2_attr.size();
			if (uv2_count > 0)
			{
				godot::PackedVector2Array packed_uv2;
				packed_uv2.resize(uv2_count);
				godot::Vector2 *dst = packed_uv2.ptrw();
				for (int i = 0; i < uv2_count; ++i)
				{
					const godot::Variant &val = uv2_attr[i];
					if (val.get_type() == godot::Variant::VECTOR2)
					{
						dst[i] = val;
					}
					else
					{
						const godot::Vector3 v = val;
						dst[i] = godot::Vector2(v.x, v.y);
					}
				}
				surface_array[godot::Mesh::ARRAY_TEX_UV2] = packed_uv2;
			}
		}
		// Tangent calculation
		if (filtered_point_attrs.has("tangentu") && filtered_point_attrs.has("tangentv") && filtered_point_attrs.has("N"))
		{
			godot::Array tangentu_attr = filtered_point_attrs["tangentu"];
			godot::Array tangentv_attr = filtered_point_attrs["tangentv"];
			godot::Array normal_attr = filtered_point_attrs["N"];

			if (tangentu_attr.size() > 0 && tangentv_attr.size() > 0 && normal_attr.size() > 0)
			{
				// Ensure all arrays have the same size
				int vertex_count = tangentu_attr.size();
				if (tangentv_attr.size() != vertex_count || normal_attr.size() != vertex_count)
				{
					HEGo::Util::Log::error(HEGo::Util::Log::Category::OUTPUT, "Tangent arrays and normal array size mismatch!");
				}
				else
				{
					HEGo::Util::Log::debug(HEGo::Util::Log::Category::OUTPUT, "Calculating tangents");
					godot::PackedFloat32Array tangent_array;
					tangent_array.resize(vertex_count * 4); // 4 floats per vertex: [tangent.x, tangent.y, tangent.z, bitangent_sign]
					float *dst = tangent_array.ptrw();

					for (int i = 0; i < vertex_count; i++)
					{
						const godot::Vector3 tangent = tangentu_attr[i];
						const godot::Vector3 bitangent = tangentv_attr[i];
						const godot::Vector3 normal = normal_attr[i];

						const godot::Vector3 expected_bitangent = normal.cross(tangent).normalized();
						const float bitangent_sign = expected_bitangent.dot(bitangent) >= 0.0f ? 1.0f : -1.0f;

						const int idx = i * 4;
						dst[idx + 0] = tangent.x;
						dst[idx + 1] = tangent.y;
						dst[idx + 2] = tangent.z;
						dst[idx + 3] = bitangent_sign;
					}

					surface_array[godot::Mesh::ARRAY_TANGENT] = tangent_array;
				}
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
	// Get the keys from the point_attrs dictionary
	godot::Array keys = point_attrs.keys();
	godot::Array first_attr = point_attrs[keys[0]];
	const int point_count = first_attr.size();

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

	// Step 3: Filter point_attrs arrays by iterating ONLY the used points (O(used) per attribute).
	godot::Dictionary filtered_point_attrs;
	const int used_count = static_cast<int>(used_points.size());

	for (int key_index = 0; key_index < keys.size(); ++key_index)
	{
		const godot::Variant key = keys[key_index];
		const godot::Array original_array = point_attrs[key];
		const int orig_size = original_array.size();
		godot::Array filtered_array;
		if (orig_size > 0)
		{
			filtered_array.resize(used_count);
			for (int out_i = 0; out_i < used_count; ++out_i)
			{
				const int src_i = used_points[static_cast<size_t>(out_i)];
				filtered_array[out_i] = src_i < orig_size ? original_array[src_i] : godot::Variant();
			}
		}
		filtered_point_attrs[key] = filtered_array;
	}

	// Step 4: Replace the original point_attrs with the filtered version. The
	// caller applies the mapping to its own vertices; the shared vertex list is
	// left alone.
	point_attrs = filtered_point_attrs;
	return index_mapping;
}

} // namespace Geo
} // namespace Util
} // namespace HEGo