#include "util/geo/input.h"

#include "hapi/houdini_api.h"
#include "util/attrib/set_attribs.h"
#include "util/geo/transform.h"
#include "util/hash/fnv.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"

#include <godot_cpp/classes/base_material3d.hpp>
#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Geo
{
godot::PackedStringArray get_input_names(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	godot::PackedStringArray result;
	// Validate inputs
	if (!session_mgr || node_id < 0)
	{
		return result; // Return empty array on invalid input
	}

	HAPI_Session *session = session_mgr->get_session();
	if (!session)
	{
		return result; // Return empty array if session is invalid
	}

	// Get node info
	HAPI_NodeInfo node_info;
	if (HoudiniApi::GetNodeInfo(session, node_id, &node_info) != HAPI_RESULT_SUCCESS)
	{
		return result; // Return empty array on failure
	}

	// Collect all input name handles first, then resolve in one deduplicated batch call.
	std::vector<HAPI_StringHandle> handles;
	handles.reserve(static_cast<size_t>(node_info.inputCount));
	for (int i = 0; i < node_info.inputCount; ++i)
	{
		HAPI_StringHandle name_handle = 0;
		if (HoudiniApi::GetNodeInputName(session, node_id, i, &name_handle) == HAPI_RESULT_SUCCESS)
		{
			handles.push_back(name_handle);
		}
	}

	if (!handles.empty())
	{
		result = GodotHAPI::Util::Hapi::get_strings_batch_packed(session, handles.data(), static_cast<int>(handles.size()));
	}

	return result;
}

HAPI_NodeId create_input_from_mesh_instance_3d(
		HoudiniSessionManager *session_mgr, godot::MeshInstance3D *mesh_instance_3d, HAPI_NodeId node_id, const godot::Array &attributes)
{
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Creating Input node");
	if (mesh_instance_3d == nullptr)
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::INPUT, "Mesh instance 3D is null, can't send to Houdini!");
		return -1;
	}
	godot::Ref<godot::Mesh> mesh = mesh_instance_3d->get_mesh();
	if (mesh.is_null() || !mesh.is_valid())
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::INPUT, "Mesh is null or invalid, can't send to Houdini!");
		return -1;
	}

	godot::Transform3D transform = mesh_instance_3d->get_global_transform();

	node_id = create_input_from_mesh(session_mgr, mesh, node_id, attributes);

	set_object_transform(session_mgr, node_id, transform);

	return node_id;
}

HAPI_NodeId create_input_from_path_3d(HoudiniSessionManager *session_mgr, godot::Path3D *path_3d, HAPI_NodeId node_id, float target_length)
{
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Setting input curve");
	if (path_3d == nullptr)
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::INPUT, "Path3D is null, can't send to Houdini!");
		return -1;
	}
	godot::Ref<godot::Curve3D> curve3d = path_3d->get_curve();
	if (curve3d.is_null() || !curve3d.is_valid())
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::INPUT, "Curve3D is null or invalid, can't send to Houdini!");
		return -1;
	}

	godot::Transform3D transform = path_3d->get_global_transform();

	godot::PackedVector3Array tessellated = curve3d->tessellate_even_length(10, target_length);
	node_id = create_input_from_curve3d(session_mgr, tessellated, node_id);
	session_mgr->wait_for_ready();

	set_object_transform(session_mgr, node_id, transform);

	return node_id;
}

HAPI_NodeId create_merge_sop(HoudiniSessionManager *session_mgr, HAPI_NodeId node_id)
{
	return GodotHAPI::Util::Node::instantiate_hda_from_name(session_mgr, "Sop/merge", node_id);
}

void connect_node_input(HoudiniSessionManager *session_mgr, HAPI_NodeId target_node_id, int input_index, HAPI_NodeId source_node_id, int output_index)
{
	HOUDINI_CHECK_ERROR(HoudiniApi::ConnectNodeInput(session_mgr->get_session(), target_node_id, input_index, source_node_id, output_index));
}

void disconnect_node_inputs(HoudiniSessionManager *session_mgr, HAPI_NodeId target_node_id)
{
	HAPI_NodeInfo node_info = HoudiniApi::NodeInfo_Create();
	HOUDINI_CHECK_ERROR(HoudiniApi::GetNodeInfo(session_mgr->get_session(), target_node_id, &node_info));
	for (int i = 0; i < node_info.inputCount; i++)
	{
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Disconnecting node slot " + godot::String::num(i));
		HAPI_NodeId input_id = -1;
		HOUDINI_CHECK_ERROR(HoudiniApi::QueryNodeInput(session_mgr->get_session(), target_node_id, i, &input_id));
		if (input_id == -1)
		{
			break;
		}
		GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "disconnecting node id " + godot::String::num(input_id));
		HOUDINI_CHECK_ERROR(HoudiniApi::DisconnectNodeInput(session_mgr->get_session(), target_node_id, i));
	}
}

void connect_to_merge(HoudiniSessionManager *session_mgr, HAPI_NodeId merge_node_id, godot::PackedInt32Array sources)
{
	disconnect_node_inputs(session_mgr, merge_node_id);
	for (int i = 0; i < sources.size(); i++)
	{
		connect_node_input(session_mgr, merge_node_id, i, sources[i], 0);
	}
}

HAPI_NodeId create_input_from_curve3d(HoudiniSessionManager *session_mgr, const godot::PackedVector3Array &positions, HAPI_NodeId node_id)
{
	const HAPI_Session *session = session_mgr->get_session();

	// Flatten the Vector3 data into a float array
	std::vector<float> positions_array;
	positions_array.reserve(positions.size() * 3);

	for (int i = 0; i < positions.size(); ++i)
	{
		godot::Vector3 point = positions[i];
		positions_array.push_back(point.x);
		positions_array.push_back(point.y);
		positions_array.push_back(point.z);
	}

	HOUDINI_CHECK_ERROR(HoudiniApi::SetInputCurvePositions(session, node_id, 0, positions_array.data(), 0, positions.size() * 3));
	return node_id;
}

MeshInputData extract_mesh_input_data(const godot::Ref<godot::Mesh> &mesh, const godot::Array &attributes)
{
	using namespace GodotHAPI::Util::Hash;
	MeshInputData data;
	data.attributes = attributes;
	uint64_t hash = FNV_OFFSET;

	if (mesh.is_null() || !mesh.is_valid())
	{
		data.hash = hash;
		return data;
	}

	data.name = mesh->get_name();
	const int surface_count = mesh->get_surface_count();
	hash = hash_combine(hash, static_cast<uint64_t>(surface_count));

	// Pull each surface's arrays ONCE on the main thread.
	struct SurfaceBuffers
	{
		godot::PackedVector3Array positions;
		godot::PackedColorArray colors;
		godot::PackedInt32Array indices;
	};
	std::vector<SurfaceBuffers> surfaces(static_cast<size_t>(surface_count));
	data.materials.reserve(static_cast<size_t>(surface_count));

	int npoints = 0;
	int nvertices = 0;
	for (int i = 0; i < surface_count; ++i)
	{
		const godot::Array surface_array = mesh->surface_get_arrays(i);
		SurfaceBuffers &sb = surfaces[static_cast<size_t>(i)];
		sb.positions = surface_array[godot::Mesh::ARRAY_VERTEX];
		sb.colors = surface_array[godot::Mesh::ARRAY_COLOR];
		sb.indices = surface_array[godot::Mesh::ARRAY_INDEX];

		hash = hash_packed_vector3(sb.positions, hash);
		hash = hash_packed_color(sb.colors, hash);
		hash = hash_packed_int32(sb.indices, hash);

		const godot::Ref<godot::Material> mat = mesh->surface_get_material(i);
		const godot::String path = mat.is_valid() ? mat->get_path() : godot::String("empty");
		hash = hash_string(path, hash);
		data.materials.push_back(std::string(path.utf8().get_data()));

		const int pos_size = static_cast<int>(sb.positions.size());
		const int idx_size = static_cast<int>(sb.indices.size());
		npoints += pos_size;
		nvertices += (idx_size > 0) ? idx_size : pos_size;
	}

	hash = hash_array(attributes, hash);
	data.hash = hash;
	data.point_count = npoints;
	data.vertex_count = nvertices;
	data.face_count = nvertices / 3;

	data.positions.reserve(static_cast<size_t>(npoints) * 3);
	data.colors.reserve(static_cast<size_t>(npoints) * 3);
	data.vertices.reserve(static_cast<size_t>(nvertices));
	data.prim_surface_ids.reserve(static_cast<size_t>(data.face_count));
	data.prim_material_indices.reserve(static_cast<size_t>(data.face_count));
	data.face_counts.assign(static_cast<size_t>(data.face_count), 3);

	int position_start_id = 0;
	for (int i = 0; i < surface_count; ++i)
	{
		const SurfaceBuffers &sb = surfaces[static_cast<size_t>(i)];
		const int pos_size = static_cast<int>(sb.positions.size());
		const int col_size = static_cast<int>(sb.colors.size());
		const int idx_size = static_cast<int>(sb.indices.size());
		const bool has_indices = idx_size > 0;
		const int prim_count = has_indices ? (idx_size / 3) : (pos_size / 3);

		const godot::Vector3 *pos_ptr = sb.positions.ptr();
		const godot::Color *col_ptr = col_size > 0 ? sb.colors.ptr() : nullptr;

		for (int j = 0; j < pos_size; ++j)
		{
			data.positions.push_back(pos_ptr[j].x);
			data.positions.push_back(pos_ptr[j].y);
			data.positions.push_back(pos_ptr[j].z);

			if (col_ptr != nullptr && j < col_size)
			{
				data.colors.push_back(col_ptr[j].r);
				data.colors.push_back(col_ptr[j].g);
				data.colors.push_back(col_ptr[j].b);
			}
			else
			{
				data.colors.push_back(1.0f);
				data.colors.push_back(1.0f);
				data.colors.push_back(1.0f);
			}
		}

		for (int j = 0; j < prim_count; ++j)
		{
			data.prim_surface_ids.push_back(i);
			data.prim_material_indices.push_back(i);
		}

		if (has_indices)
		{
			const int32_t *idx_ptr = sb.indices.ptr();
			for (int j = 0; j < idx_size; ++j)
			{
				data.vertices.push_back(position_start_id + idx_ptr[j]);
			}
		}
		else
		{
			for (int j = 0; j < pos_size; ++j)
			{
				data.vertices.push_back(position_start_id + j);
			}
		}

		position_start_id += pos_size;
	}

	return data;
}

HAPI_NodeId create_input_from_mesh_data(HoudiniSessionManager *session_mgr, const MeshInputData &data, HAPI_NodeId node_id)
{
	const HAPI_Session *session = session_mgr->get_session();

	node_id = GodotHAPI::Util::Node::create_and_cook_input_node(session_mgr, data.name, node_id);

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Setting mesh");

	HAPI_PartInfo node_part = HoudiniApi::PartInfo_Create();
	node_part.type = HAPI_PARTTYPE_MESH;
	node_part.faceCount = data.face_count;
	node_part.vertexCount = data.vertex_count;
	node_part.pointCount = data.point_count;

	HOUDINI_CHECK_ERROR(HoudiniApi::SetPartInfo(session, node_id, 0, &node_part));

	if (data.point_count > 0)
	{
		HAPI_AttributeInfo node_point_info_P = HoudiniApi::AttributeInfo_Create();
		node_point_info_P.count = data.point_count;
		node_point_info_P.tupleSize = 3;
		node_point_info_P.exists = true;
		node_point_info_P.storage = HAPI_STORAGETYPE_FLOAT;
		node_point_info_P.owner = HAPI_ATTROWNER_POINT;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "P", &node_point_info_P));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, "P", &node_point_info_P, data.positions.data(), 0, data.point_count));

		HAPI_AttributeInfo node_point_info_Cd = HoudiniApi::AttributeInfo_Create();
		node_point_info_Cd.count = data.point_count;
		node_point_info_Cd.tupleSize = 3;
		node_point_info_Cd.exists = true;
		node_point_info_Cd.storage = HAPI_STORAGETYPE_FLOAT;
		node_point_info_Cd.owner = HAPI_ATTROWNER_POINT;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "Cd", &node_point_info_Cd));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, "Cd", &node_point_info_Cd, data.colors.data(), 0, data.point_count));
	}

	if (data.face_count > 0)
	{
		HAPI_AttributeInfo node_prim_info_godot_surface_id = HoudiniApi::AttributeInfo_Create();
		node_prim_info_godot_surface_id.count = data.face_count;
		node_prim_info_godot_surface_id.tupleSize = 1;
		node_prim_info_godot_surface_id.exists = true;
		node_prim_info_godot_surface_id.storage = HAPI_STORAGETYPE_INT;
		node_prim_info_godot_surface_id.owner = HAPI_ATTROWNER_PRIM;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "_godot_surface_id", &node_prim_info_godot_surface_id));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeIntData(
				session, node_id, 0, "_godot_surface_id", &node_prim_info_godot_surface_id, data.prim_surface_ids.data(), 0, data.face_count));

		std::vector<const char *> material_pointers;
		material_pointers.reserve(data.prim_material_indices.size());
		for (int mat_idx : data.prim_material_indices)
		{
			material_pointers.push_back(data.materials[static_cast<size_t>(mat_idx)].c_str());
		}

		HAPI_AttributeInfo node_prim_info_godot_material = HoudiniApi::AttributeInfo_Create();
		node_prim_info_godot_material.count = data.face_count;
		node_prim_info_godot_material.tupleSize = 1;
		node_prim_info_godot_material.exists = true;
		node_prim_info_godot_material.storage = HAPI_STORAGETYPE_STRING;
		node_prim_info_godot_material.owner = HAPI_ATTROWNER_PRIM;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "_godot_surface_material", &node_prim_info_godot_material));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeStringData(
				session, node_id, 0, "_godot_surface_material", &node_prim_info_godot_material, material_pointers.data(), 0, data.face_count));
	}

	GodotHAPI::Util::Attribs::apply_attributes(session, node_id, 0, data.attributes, data.vertex_count, data.face_count);

	if (data.vertex_count > 0)
	{
		HOUDINI_CHECK_ERROR(HoudiniApi::SetVertexList(session, node_id, 0, data.vertices.data(), 0, data.vertex_count));
	}
	if (data.face_count > 0)
	{
		HOUDINI_CHECK_ERROR(HoudiniApi::SetFaceCounts(session, node_id, 0, data.face_counts.data(), 0, data.face_count));
	}

	HOUDINI_CHECK_ERROR(HoudiniApi::CommitGeo(session, node_id));

	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Finished creating input node");

	return node_id;
}

HAPI_NodeId create_input_from_mesh(HoudiniSessionManager *session_mgr, godot::Ref<godot::Mesh> mesh, HAPI_NodeId node_id, const godot::Array &attributes)
{
	GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::INPUT, "Loading Godot mesh arrays into vectors");
	const MeshInputData data = extract_mesh_input_data(mesh, attributes);
	return create_input_from_mesh_data(session_mgr, data, node_id);
}

HAPI_NodeId create_input_from_bezier_curve(HoudiniSessionManager *session_mgr, const godot::PackedVector3Array &control_points,
		const godot::PackedFloat32Array &tilts, bool closed, HAPI_NodeId node_id)
{
	const HAPI_Session *session = session_mgr->get_session();
	node_id = GodotHAPI::Util::Node::create_and_cook_input_node(session_mgr, "BezierCurve", node_id);

	const int cv_count = static_cast<int>(control_points.size());
	if (cv_count < 2)
	{
		return node_id;
	}

	const bool is_cubic_bezier = (cv_count >= 4 && ((cv_count - 1) % 3 == 0));
	const int order = is_cubic_bezier ? 4 : 2;

	HAPI_PartInfo part = HoudiniApi::PartInfo_Create();
	part.type = HAPI_PARTTYPE_CURVE;
	part.faceCount = 1;
	part.vertexCount = cv_count;
	part.pointCount = cv_count;
	HOUDINI_CHECK_ERROR(HoudiniApi::SetPartInfo(session, node_id, 0, &part));

	HAPI_CurveInfo curve_info = HoudiniApi::CurveInfo_Create();
	curve_info.curveType = is_cubic_bezier ? HAPI_CURVETYPE_BEZIER : HAPI_CURVETYPE_LINEAR;
	curve_info.curveCount = 1;
	curve_info.vertexCount = cv_count;
	curve_info.knotCount = 0;
	curve_info.isPeriodic = closed;
	curve_info.isRational = false;
	curve_info.order = order;
	curve_info.hasKnots = false;
	HOUDINI_CHECK_ERROR(HoudiniApi::SetCurveInfo(session, node_id, 0, &curve_info));
	HOUDINI_CHECK_ERROR(HoudiniApi::SetCurveCounts(session, node_id, 0, &cv_count, 0, 1));
	HOUDINI_CHECK_ERROR(HoudiniApi::SetCurveOrders(session, node_id, 0, &order, 0, 1));

	std::vector<float> pos_floats;
	pos_floats.reserve(static_cast<size_t>(cv_count) * 3);
	const godot::Vector3 *p_ptr = control_points.ptr();
	for (int i = 0; i < cv_count; ++i)
	{
		pos_floats.push_back(p_ptr[i].x);
		pos_floats.push_back(p_ptr[i].y);
		pos_floats.push_back(p_ptr[i].z);
	}

	HAPI_AttributeInfo p_info = HoudiniApi::AttributeInfo_Create();
	p_info.count = cv_count;
	p_info.tupleSize = 3;
	p_info.exists = true;
	p_info.storage = HAPI_STORAGETYPE_FLOAT;
	p_info.owner = HAPI_ATTROWNER_POINT;
	HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "P", &p_info));
	HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, "P", &p_info, pos_floats.data(), 0, cv_count));

	if (tilts.size() == cv_count)
	{
		HAPI_AttributeInfo tilt_info = HoudiniApi::AttributeInfo_Create();
		tilt_info.count = cv_count;
		tilt_info.tupleSize = 1;
		tilt_info.exists = true;
		tilt_info.storage = HAPI_STORAGETYPE_FLOAT;
		tilt_info.owner = HAPI_ATTROWNER_POINT;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "tilt", &tilt_info));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, "tilt", &tilt_info, tilts.ptr(), 0, cv_count));
	}

	HOUDINI_CHECK_ERROR(HoudiniApi::CommitGeo(session, node_id));
	return node_id;
}

HAPI_NodeId create_input_from_points(HoudiniSessionManager *session_mgr, const godot::PackedVector3Array &positions,
		const godot::Dictionary &point_attrs, HAPI_NodeId node_id)
{
	const HAPI_Session *session = session_mgr->get_session();
	node_id = GodotHAPI::Util::Node::create_and_cook_input_node(session_mgr, "PointCloud", node_id);

	const int count = static_cast<int>(positions.size());
	HAPI_PartInfo part = HoudiniApi::PartInfo_Create();
	part.type = HAPI_PARTTYPE_MESH;
	part.faceCount = 0;
	part.vertexCount = 0;
	part.pointCount = count;
	HOUDINI_CHECK_ERROR(HoudiniApi::SetPartInfo(session, node_id, 0, &part));

	if (count > 0)
	{
		std::vector<float> pos_floats;
		pos_floats.reserve(static_cast<size_t>(count) * 3);
		const godot::Vector3 *p_ptr = positions.ptr();
		for (int i = 0; i < count; ++i)
		{
			pos_floats.push_back(p_ptr[i].x);
			pos_floats.push_back(p_ptr[i].y);
			pos_floats.push_back(p_ptr[i].z);
		}
		HAPI_AttributeInfo p_info = HoudiniApi::AttributeInfo_Create();
		p_info.count = count;
		p_info.tupleSize = 3;
		p_info.exists = true;
		p_info.storage = HAPI_STORAGETYPE_FLOAT;
		p_info.owner = HAPI_ATTROWNER_POINT;
		HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, "P", &p_info));
		HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, "P", &p_info, pos_floats.data(), 0, count));

		godot::Array keys = point_attrs.keys();
		for (int k = 0; k < keys.size(); ++k)
		{
			const godot::String attr_name = keys[k];
			if (attr_name.is_empty() || attr_name == "P")
			{
				continue;
			}
			const godot::CharString name_cs = attr_name.utf8();
			const godot::Variant val = point_attrs[keys[k]];
			const godot::Variant::Type vt = val.get_type();

			if (vt == godot::Variant::PACKED_FLOAT32_ARRAY)
			{
				const godot::PackedFloat32Array arr = val;
				if (arr.size() == count)
				{
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = 1;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_FLOAT;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, name_cs.get_data(), &ai, arr.ptr(), 0, count));
				}
			}
			else if (vt == godot::Variant::PACKED_INT32_ARRAY)
			{
				const godot::PackedInt32Array arr = val;
				if (arr.size() == count)
				{
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = 1;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_INT;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeIntData(session, node_id, 0, name_cs.get_data(), &ai, arr.ptr(), 0, count));
				}
			}
			else if (vt == godot::Variant::PACKED_VECTOR2_ARRAY)
			{
				const godot::PackedVector2Array arr = val;
				if (arr.size() == count)
				{
					std::vector<float> buf(static_cast<size_t>(count) * 2);
					const godot::Vector2 *src = arr.ptr();
					for (int i = 0; i < count; ++i)
					{
						buf[static_cast<size_t>(i) * 2 + 0] = src[i].x;
						buf[static_cast<size_t>(i) * 2 + 1] = src[i].y;
					}
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = 2;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_FLOAT;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, name_cs.get_data(), &ai, buf.data(), 0, count));
				}
			}
			else if (vt == godot::Variant::PACKED_VECTOR3_ARRAY)
			{
				const godot::PackedVector3Array arr = val;
				if (arr.size() == count)
				{
					std::vector<float> buf(static_cast<size_t>(count) * 3);
					const godot::Vector3 *src = arr.ptr();
					for (int i = 0; i < count; ++i)
					{
						buf[static_cast<size_t>(i) * 3 + 0] = src[i].x;
						buf[static_cast<size_t>(i) * 3 + 1] = src[i].y;
						buf[static_cast<size_t>(i) * 3 + 2] = src[i].z;
					}
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = 3;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_FLOAT;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, name_cs.get_data(), &ai, buf.data(), 0, count));
				}
			}
			else if (vt == godot::Variant::PACKED_COLOR_ARRAY)
			{
				const godot::PackedColorArray arr = val;
				if (arr.size() == count)
				{
					const int tuple = (attr_name == "Cd") ? 3 : 4;
					std::vector<float> buf(static_cast<size_t>(count) * static_cast<size_t>(tuple));
					const godot::Color *src = arr.ptr();
					for (int i = 0; i < count; ++i)
					{
						buf[static_cast<size_t>(i) * tuple + 0] = src[i].r;
						buf[static_cast<size_t>(i) * tuple + 1] = src[i].g;
						buf[static_cast<size_t>(i) * tuple + 2] = src[i].b;
						if (tuple == 4)
						{
							buf[static_cast<size_t>(i) * tuple + 3] = src[i].a;
						}
					}
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = tuple;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_FLOAT;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, name_cs.get_data(), &ai, buf.data(), 0, count));
				}
			}
			else if (vt == godot::Variant::PACKED_STRING_ARRAY)
			{
				const godot::PackedStringArray arr = val;
				if (arr.size() == count)
				{
					std::vector<std::string> storage(static_cast<size_t>(count));
					std::vector<const char *> ptrs(static_cast<size_t>(count));
					for (int i = 0; i < count; ++i)
					{
						storage[static_cast<size_t>(i)] = arr[i].utf8().get_data();
						ptrs[static_cast<size_t>(i)] = storage[static_cast<size_t>(i)].c_str();
					}
					HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
					ai.count = count;
					ai.tupleSize = 1;
					ai.exists = true;
					ai.storage = HAPI_STORAGETYPE_STRING;
					ai.owner = HAPI_ATTROWNER_POINT;
					HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
					HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeStringData(session, node_id, 0, name_cs.get_data(), &ai, ptrs.data(), 0, count));
				}
			}
			else if (vt == godot::Variant::ARRAY)
			{
				const godot::Array arr = val;
				if (arr.size() == count && count > 0)
				{
					const godot::Variant::Type et = arr[0].get_type();
					if (et == godot::Variant::QUATERNION || et == godot::Variant::VECTOR4)
					{
						std::vector<float> buf(static_cast<size_t>(count) * 4);
						for (int i = 0; i < count; ++i)
						{
							if (et == godot::Variant::QUATERNION)
							{
								const godot::Quaternion q = arr[i];
								buf[static_cast<size_t>(i) * 4 + 0] = q.x;
								buf[static_cast<size_t>(i) * 4 + 1] = q.y;
								buf[static_cast<size_t>(i) * 4 + 2] = q.z;
								buf[static_cast<size_t>(i) * 4 + 3] = q.w;
							}
							else
							{
								const godot::Vector4 v4 = arr[i];
								buf[static_cast<size_t>(i) * 4 + 0] = v4.x;
								buf[static_cast<size_t>(i) * 4 + 1] = v4.y;
								buf[static_cast<size_t>(i) * 4 + 2] = v4.z;
								buf[static_cast<size_t>(i) * 4 + 3] = v4.w;
							}
						}
						HAPI_AttributeInfo ai = HoudiniApi::AttributeInfo_Create();
						ai.count = count;
						ai.tupleSize = 4;
						ai.exists = true;
						ai.storage = HAPI_STORAGETYPE_FLOAT;
						ai.owner = HAPI_ATTROWNER_POINT;
						HOUDINI_CHECK_ERROR(HoudiniApi::AddAttribute(session, node_id, 0, name_cs.get_data(), &ai));
						HOUDINI_CHECK_ERROR(HoudiniApi::SetAttributeFloatData(session, node_id, 0, name_cs.get_data(), &ai, buf.data(), 0, count));
					}
				}
			}
		}
	}

	HOUDINI_CHECK_ERROR(HoudiniApi::CommitGeo(session, node_id));
	return node_id;
}

} // namespace Geo
} // namespace Util
} // namespace GodotHAPI
