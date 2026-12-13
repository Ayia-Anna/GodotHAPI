#include "util/attrib/fetch_attribs.h"

#include "util/houdini_util.h"
#include "util/log/log.h"

#include <cstdint>
#include <godot_cpp/classes/json.hpp>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Attribs
{
namespace
{
godot::Array parse_dictionary_handles(const HAPI_Session *session, const HAPI_StringHandle *handles, int count, const char *attrib_name, bool log_errors)
{
	godot::Array attrib_data;
	if (count <= 0)
	{
		return attrib_data;
	}

	const std::vector<godot::String> json_strings = GodotHAPI::Util::Hapi::get_strings_batch(session, handles, count);
	attrib_data.resize(count);

	int invalid_count = 0;
	int first_invalid_index = -1;
	for (int i = 0; i < count; ++i)
	{
		const godot::String &json_string = json_strings[static_cast<size_t>(i)];
		if (json_string.is_empty())
		{
			attrib_data[i] = godot::Variant();
			continue;
		}
		godot::Variant parsed = godot::JSON::parse_string(json_string);
		if (parsed.get_type() == godot::Variant::DICTIONARY)
		{
			attrib_data[i] = parsed;
		}
		else
		{
			attrib_data[i] = godot::Variant();
			invalid_count++;
			if (first_invalid_index < 0)
			{
				first_invalid_index = i;
			}
		}
	}

	if (log_errors && invalid_count > 0)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::ATTRIB,
				godot::String(attrib_name) + " contains invalid JSON dictionary format on " + godot::String::num_int64(invalid_count) +
						" element(s), first at index " + godot::String::num_int64(first_invalid_index));
	}

	return attrib_data;
}

template <typename T>
void pack_int_tuples(const std::vector<T> &raw, int count, int tuple_size, godot::Array &out_values)
{
	out_values.resize(count);
	if (tuple_size == 1)
	{
		for (int i = 0; i < count; ++i)
		{
			out_values[i] = static_cast<int64_t>(raw[static_cast<size_t>(i)]);
		}
	}
	else if (tuple_size == 2)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 2;
			out_values[i] = godot::Vector2i(static_cast<int32_t>(raw[base]), static_cast<int32_t>(raw[base + 1]));
		}
	}
	else if (tuple_size == 3)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 3;
			out_values[i] = godot::Vector3i(static_cast<int32_t>(raw[base]), static_cast<int32_t>(raw[base + 1]), static_cast<int32_t>(raw[base + 2]));
		}
	}
	else if (tuple_size == 4)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 4;
			out_values[i] = godot::Vector4i(static_cast<int32_t>(raw[base]), static_cast<int32_t>(raw[base + 1]), static_cast<int32_t>(raw[base + 2]),
					static_cast<int32_t>(raw[base + 3]));
		}
	}
}

template <typename T>
void pack_float_tuples(const std::vector<T> &raw, int count, int tuple_size, godot::Array &out_values)
{
	out_values.resize(count);
	if (tuple_size == 1)
	{
		for (int i = 0; i < count; ++i)
		{
			out_values[i] = static_cast<double>(raw[static_cast<size_t>(i)]);
		}
	}
	else if (tuple_size == 2)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 2;
			out_values[i] = godot::Vector2(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]));
		}
	}
	else if (tuple_size == 3)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 3;
			out_values[i] = godot::Vector3(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]), static_cast<float>(raw[base + 2]));
		}
	}
	else if (tuple_size == 4)
	{
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 4;
			out_values[i] = godot::Vector4(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]), static_cast<float>(raw[base + 2]),
					static_cast<float>(raw[base + 3]));
		}
	}
}

godot::Variant fetch_float_tuple(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info,
		HAPI_AttributeOwner owner, const char *attrib_name, int expected_tuple_size)
{
	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));

	if (!attrib_info.exists)
	{
		return godot::Variant();
	}
	if (attrib_info.tupleSize != expected_tuple_size)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " has wrong tuple size!");
		return godot::Variant();
	}

	std::vector<float> temp_data(static_cast<size_t>(attrib_info.count) * static_cast<size_t>(expected_tuple_size));
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloatData(
			session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));

	godot::Array attrib_data;
	pack_float_tuples(temp_data, attrib_info.count, expected_tuple_size, attrib_data);
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " attribute count: " + godot::String::num_int64(attrib_data.size()));
	return attrib_data;
}

godot::Variant fetch_int_tuple(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info,
		HAPI_AttributeOwner owner, const char *attrib_name, int expected_tuple_size)
{
	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));

	if (!attrib_info.exists)
	{
		return godot::Variant();
	}
	if (attrib_info.tupleSize != expected_tuple_size)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " has wrong tuple size!");
		return godot::Variant();
	}

	std::vector<int> temp_data(static_cast<size_t>(attrib_info.count) * static_cast<size_t>(expected_tuple_size));
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeIntData(
			session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));

	godot::Array attrib_data;
	pack_int_tuples(temp_data, attrib_info.count, expected_tuple_size, attrib_data);
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " attribute count: " + godot::String::num_int64(attrib_data.size()));
	return attrib_data;
}
} // namespace

godot::Variant fetch_dict(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));

	if (!attrib_info.exists)
	{
		return godot::Variant();
	}
	if (attrib_info.storage != HAPI_STORAGETYPE_DICTIONARY)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " is not a dictionary attribute!");
		return godot::Variant();
	}

	const int total = attrib_info.count * attrib_info.tupleSize;
	std::vector<HAPI_StringHandle> temp_data(static_cast<size_t>(total));
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeDictionaryData(
			session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, temp_data.data(), 0, attrib_info.count));

	godot::Array attrib_data = parse_dictionary_handles(session, temp_data.data(), total, attrib_name, true);
	GodotHAPI::Util::Log::debug(
			GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " dictionary attribute count: " + godot::String::num_int64(attrib_data.size()));
	return attrib_data;
}

godot::Variant fetch_float(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_float_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 1);
}

godot::Variant fetch_vector2(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_float_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 2);
}

godot::Variant fetch_vector3(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_float_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 3);
}

godot::Variant fetch_vector4(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_float_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 4);
}

godot::Variant fetch_int(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_int_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 1);
}

godot::Variant fetch_vector2i(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_int_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 2);
}

godot::Variant fetch_vector3i(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_int_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 3);
}

godot::Variant fetch_vector4i(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	return fetch_int_tuple(session, mesh_geo_info, mesh_part_info, owner, attrib_name, 4);
}

godot::Variant fetch_string(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));

	if (!attrib_info.exists)
	{
		return godot::Variant();
	}
	if (attrib_info.tupleSize != 1)
	{
		GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " has wrong tuple size!");
		return godot::Variant();
	}

	std::vector<HAPI_StringHandle> string_handles(static_cast<size_t>(attrib_info.count));
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeStringData(
			session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, string_handles.data(), 0, attrib_info.count));

	const std::vector<godot::String> resolved = GodotHAPI::Util::Hapi::get_strings_batch(session, string_handles.data(), attrib_info.count);
	godot::Array attrib_data;
	attrib_data.resize(attrib_info.count);
	for (int i = 0; i < attrib_info.count; ++i)
	{
		attrib_data[i] = resolved[static_cast<size_t>(i)];
	}
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::ATTRIB, godot::String(attrib_name) + " attribute count: " + godot::String::num_int64(attrib_data.size()));
	return attrib_data;
}

godot::Variant fetch_by_name(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	godot::Array values;

	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));
	if (!attrib_info.exists)
	{
		if (owner == HAPI_ATTROWNER_PRIM)
		{
			values.resize(mesh_part_info.faceCount);
		}
		else if (owner == HAPI_ATTROWNER_POINT)
		{
			values.resize(mesh_part_info.pointCount);
		}
		else if (owner == HAPI_ATTROWNER_VERTEX)
		{
			values.resize(mesh_part_info.vertexCount);
		}
		else if (owner == HAPI_ATTROWNER_DETAIL)
		{
			values.resize(1);
		}
		return values;
	}

	if (attrib_info.count <= 0)
	{
		return values;
	}

	const size_t total_elems = static_cast<size_t>(attrib_info.count) * static_cast<size_t>(attrib_info.tupleSize);

	switch (attrib_info.storage)
	{
		case HAPI_STORAGETYPE_INT:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<int> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeIntData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_int_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT64:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int64> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt64Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_int_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_UINT8:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_UInt8> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeUInt8Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_int_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT8:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int8> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt8Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_int_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT16:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int16> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt16Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_int_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_FLOAT:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<float> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloatData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_float_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_FLOAT64:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<double> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloat64Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				pack_float_tuples(temp_data, attrib_info.count, attrib_info.tupleSize, values);
			}
			break;
		}
		case HAPI_STORAGETYPE_STRING:
		{
			std::vector<HAPI_StringHandle> string_handles(static_cast<size_t>(attrib_info.count));
			HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeStringData(
					session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, string_handles.data(), 0, attrib_info.count));

			// Deduplicated batch string fetch: repeated strings (e.g. material paths on 100k prims)
			// cross IPC only once and reuse the ref-counted godot::String storage.
			const std::vector<godot::String> resolved = GodotHAPI::Util::Hapi::get_strings_batch(session, string_handles.data(), attrib_info.count);
			values.resize(attrib_info.count);
			for (int i = 0; i < attrib_info.count; ++i)
			{
				values[i] = resolved[static_cast<size_t>(i)];
			}
			break;
		}
		case HAPI_STORAGETYPE_DICTIONARY:
		{
			const int total = attrib_info.count * attrib_info.tupleSize;
			std::vector<HAPI_StringHandle> temp_data(static_cast<size_t>(total));
			HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeDictionaryData(
					session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, temp_data.data(), 0, attrib_info.count));

			values = parse_dictionary_handles(session, temp_data.data(), total, attrib_name, false);
			break;
		}
		default:
			break;
	}

	return values;
}

template <typename T>
godot::Variant pack_int_to_variant(const std::vector<T> &raw, int count, int tuple_size)
{
	if (tuple_size == 1)
	{
		godot::PackedInt32Array out;
		out.resize(count);
		int32_t *dst = out.ptrw();
		for (int i = 0; i < count; ++i)
		{
			dst[i] = static_cast<int32_t>(raw[static_cast<size_t>(i)]);
		}
		return out;
	}
	godot::Array out;
	pack_int_tuples(raw, count, tuple_size, out);
	return out;
}

template <typename T>
godot::Variant pack_float_to_variant(const std::vector<T> &raw, int count, int tuple_size)
{
	if (tuple_size == 1)
	{
		godot::PackedFloat32Array out;
		out.resize(count);
		float *dst = out.ptrw();
		for (int i = 0; i < count; ++i)
		{
			dst[i] = static_cast<float>(raw[static_cast<size_t>(i)]);
		}
		return out;
	}
	if (tuple_size == 2)
	{
		godot::PackedVector2Array out;
		out.resize(count);
		godot::Vector2 *dst = out.ptrw();
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 2;
			dst[i] = godot::Vector2(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]));
		}
		return out;
	}
	if (tuple_size == 3)
	{
		godot::PackedVector3Array out;
		out.resize(count);
		godot::Vector3 *dst = out.ptrw();
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 3;
			dst[i] = godot::Vector3(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]), static_cast<float>(raw[base + 2]));
		}
		return out;
	}
	if (tuple_size == 4)
	{
		godot::PackedColorArray out;
		out.resize(count);
		godot::Color *dst = out.ptrw();
		for (int i = 0; i < count; ++i)
		{
			const size_t base = static_cast<size_t>(i) * 4;
			dst[i] = godot::Color(static_cast<float>(raw[base]), static_cast<float>(raw[base + 1]), static_cast<float>(raw[base + 2]),
					static_cast<float>(raw[base + 3]));
		}
		return out;
	}
	godot::Array out;
	pack_float_tuples(raw, count, tuple_size, out);
	return out;
}

godot::Variant fetch_packed_by_name(
		const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner, const char *attrib_name)
{
	HAPI_AttributeInfo attrib_info;
	HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInfo(session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, owner, &attrib_info));

	if (!attrib_info.exists || attrib_info.count <= 0)
	{
		return godot::Variant();
	}

	const size_t total_elems = static_cast<size_t>(attrib_info.count) * static_cast<size_t>(attrib_info.tupleSize);

	switch (attrib_info.storage)
	{
		case HAPI_STORAGETYPE_INT:
		{
			if (attrib_info.tupleSize == 1)
			{
				godot::PackedInt32Array out;
				out.resize(attrib_info.count);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeIntData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, out.ptrw(), 0, attrib_info.count));
				return out;
			}
			if (attrib_info.tupleSize >= 2 && attrib_info.tupleSize <= 4)
			{
				std::vector<int> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeIntData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_int_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT64:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int64> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt64Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_int_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_UINT8:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_UInt8> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeUInt8Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_int_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT8:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int8> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt8Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_int_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_INT16:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<HAPI_Int16> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeInt16Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_int_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_FLOAT:
		{
			if (attrib_info.tupleSize == 1)
			{
				godot::PackedFloat32Array out;
				out.resize(attrib_info.count);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloatData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, out.ptrw(), 0, attrib_info.count));
				return out;
			}
			if (attrib_info.tupleSize >= 2 && attrib_info.tupleSize <= 4)
			{
				std::vector<float> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloatData(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_float_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_FLOAT64:
		{
			if (attrib_info.tupleSize >= 1 && attrib_info.tupleSize <= 4)
			{
				std::vector<double> temp_data(total_elems);
				HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeFloat64Data(
						session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, -1, temp_data.data(), 0, attrib_info.count));
				return pack_float_to_variant(temp_data, attrib_info.count, attrib_info.tupleSize);
			}
			break;
		}
		case HAPI_STORAGETYPE_STRING:
		{
			std::vector<HAPI_StringHandle> string_handles(static_cast<size_t>(attrib_info.count));
			HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeStringData(
					session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, string_handles.data(), 0, attrib_info.count));
			return GodotHAPI::Util::Hapi::get_strings_batch_packed(session, string_handles.data(), attrib_info.count);
		}
		case HAPI_STORAGETYPE_DICTIONARY:
		{
			const int total = attrib_info.count * attrib_info.tupleSize;
			std::vector<HAPI_StringHandle> temp_data(static_cast<size_t>(total));
			HOUDINI_CHECK_ERROR(HoudiniApi::GetAttributeDictionaryData(
					session, mesh_geo_info.nodeId, mesh_part_info.id, attrib_name, &attrib_info, temp_data.data(), 0, attrib_info.count));
			return parse_dictionary_handles(session, temp_data.data(), total, attrib_name, false);
		}
		default:
			break;
	}

	return godot::Variant();
}

godot::Array unpack_variant_to_array(const godot::Variant &packed_or_array)
{
	switch (packed_or_array.get_type())
	{
		case godot::Variant::ARRAY:
			return packed_or_array;
		case godot::Variant::PACKED_INT32_ARRAY:
		{
			const godot::PackedInt32Array p = packed_or_array;
			const int n = p.size();
			const int32_t *src = p.ptr();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = static_cast<int64_t>(src[i]);
			}
			return out;
		}
		case godot::Variant::PACKED_FLOAT32_ARRAY:
		{
			const godot::PackedFloat32Array p = packed_or_array;
			const int n = p.size();
			const float *src = p.ptr();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = static_cast<double>(src[i]);
			}
			return out;
		}
		case godot::Variant::PACKED_VECTOR2_ARRAY:
		{
			const godot::PackedVector2Array p = packed_or_array;
			const int n = p.size();
			const godot::Vector2 *src = p.ptr();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = src[i];
			}
			return out;
		}
		case godot::Variant::PACKED_VECTOR3_ARRAY:
		{
			const godot::PackedVector3Array p = packed_or_array;
			const int n = p.size();
			const godot::Vector3 *src = p.ptr();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = src[i];
			}
			return out;
		}
		case godot::Variant::PACKED_COLOR_ARRAY:
		{
			const godot::PackedColorArray p = packed_or_array;
			const int n = p.size();
			const godot::Color *src = p.ptr();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = godot::Vector4(src[i].r, src[i].g, src[i].b, src[i].a);
			}
			return out;
		}
		case godot::Variant::PACKED_STRING_ARRAY:
		{
			const godot::PackedStringArray p = packed_or_array;
			const int n = p.size();
			godot::Array out;
			out.resize(n);
			for (int i = 0; i < n; ++i)
			{
				out[i] = p[i];
			}
			return out;
		}
		default:
			return godot::Array();
	}
}

godot::Array read_attrib_pairs(
		const HAPI_Session *session, const HAPI_GeoInfo &geo_info, const HAPI_PartInfo &part_info, HAPI_AttributeOwner owner, const godot::PackedStringArray &read_attribs)
{
	godot::Array attrs;

	for (int i = 0; i < read_attribs.size(); ++i)
	{
		const godot::String attr_name = read_attribs[i];
		if (attr_name.is_empty())
		{
			continue;
		}

		godot::Dictionary pair;
		pair["name"] = attr_name;

		const godot::Variant attr_data = GodotHAPI::Util::Attribs::fetch_by_name(session, geo_info, part_info, owner, attr_name.utf8().get_data());

		if (attr_data.get_type() == godot::Variant::ARRAY)
		{
			const godot::Array arr = attr_data;
			pair["value"] = arr.is_empty() ? godot::Variant() : arr[0];
		}
		else
		{
			pair["value"] = godot::Variant();
		}

		attrs.append(pair);
	}

	return attrs;
}
} // namespace Attribs
} // namespace Util
} // namespace GodotHAPI
