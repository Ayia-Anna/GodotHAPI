#ifndef FETCH_ATTRIBS_H
#define FETCH_ATTRIBS_H

#include "hapi/houdini_api.h"
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace GodotHAPI
{
namespace Util
{
namespace Attribs
{
godot::Variant fetch_dict(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);
godot::Variant fetch_float(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector2(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector3(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector4(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_int(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector2i(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector3i(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_vector4i(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_string(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

godot::Variant fetch_by_name(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info, HAPI_AttributeOwner owner,
		const char *attrib_name);

// P2.12 zero-boxing Packed*Array fast-path fetchers: write directly into Godot's contiguous
// Packed*Array buffers (ptrw()) without Variant boxing per element.
godot::Variant fetch_packed_by_name(const HAPI_Session *session, const HAPI_GeoInfo &mesh_geo_info, const HAPI_PartInfo &mesh_part_info,
		HAPI_AttributeOwner owner, const char *attrib_name);
godot::Array unpack_variant_to_array(const godot::Variant &packed_or_array);

godot::Array read_attrib_pairs(const HAPI_Session *session, const HAPI_GeoInfo &geo_info, const HAPI_PartInfo &part_info, HAPI_AttributeOwner owner,
		const godot::PackedStringArray &read_attribs);
} // namespace Attribs
} // namespace Util
} // namespace GodotHAPI

#endif // GODOT_HAPI_ATTRIB_FETCHER_H
