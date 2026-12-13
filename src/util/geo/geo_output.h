#ifndef GODOT_HAPI_GEO_OUTPUT_H
#define GODOT_HAPI_GEO_OUTPUT_H

#include "houdini_task.h"
#include "util/geo/geo_cache.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include <memory>
#include <vector>

namespace GodotHAPI
{

class HoudiniPointSelection;

/// A cooked node's output, queried from GDScript.
///
/// Where the fetch configs describe the wanted attributes and splits ahead of time in
/// a resource, this describes them in code, at the point of use:
/// [codeblock]
/// var output = await _await_task(asset_node.get_point_output())
/// await _await_task(output.load_attributes(["N", "up", "pscale", "godot_spawn"]))
///
/// for group in output.filter_by("godot_spawn", 1).split_by("godot_node_path"):
///     var points = group.get_points(["N", "up", "pscale"])
/// [/codeblock]
///
/// The geometry itself never leaves C++. Selections are index lists, splitting and
/// filtering happen here, and only the assembled result crosses into GDScript, so a
/// hundred thousand points do not turn into a hundred thousand Variant conversions.
///
/// Attribute values are shared with every other output of the same cook, so asking
/// for P here after the mesh output already read it costs nothing.
class HoudiniPointOutput : public godot::RefCounted
{
	GDCLASS(HoudiniPointOutput, godot::RefCounted)

public:
	/// Who an attribute belongs to, mirroring HAPI_AttributeOwner.
	enum Owner
	{
		OWNER_VERTEX = HAPI_ATTROWNER_VERTEX,
		OWNER_POINT = HAPI_ATTROWNER_POINT,
		OWNER_PRIM = HAPI_ATTROWNER_PRIM,
		OWNER_DETAIL = HAPI_ATTROWNER_DETAIL,
	};

	HoudiniPointOutput() = default;

	/// Built by HoudiniAssetNode::get_point_output() on the worker; reads P and attribute names.
	void setup(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id);

	/// Whether this output has geometry with loose points to query.
	bool is_valid() const;

	/// Number of points in the output.
	int get_point_count() const;

	/// Names of every attribute of one owner, as Houdini reports them. Available
	/// without loading anything, so an HDA can be inspected before it is read.
	godot::PackedStringArray get_attribute_names(int owner = OWNER_POINT) const;

	/// Whether an attribute of that name and owner exists.
	bool has_attribute(const godot::String &name, int owner = OWNER_POINT) const;

	/// Names of the attributes starting with [param prefix], for handling whatever
	/// an HDA chose to add without naming each one here.
	godot::PackedStringArray get_attribute_names_with_prefix(const godot::String &prefix, int owner = OWNER_POINT) const;

	/// Reads attributes from Houdini so the queries below can use them. Returns a
	/// task, because this is the only part that talks to the session.
	/// Attributes already read by this cook are served from the cache.
	godot::Ref<HoudiniTask> load_attributes(const godot::PackedStringArray &names, int owner = OWNER_POINT);

	/// P2.12 zero-boxing preload: loads attributes directly as contiguous Packed*Array buffers.
	godot::Ref<HoudiniTask> load_attributes_packed(const godot::PackedStringArray &names, int owner = OWNER_POINT);

	/// Loads attributes right here instead of through a task. Only safe on the
	/// worker thread, which is where the fetch functions already run; GDScript wants
	/// load_attributes() instead.
	void load_attributes_now(const godot::PackedStringArray &names, int owner = OWNER_POINT);

	/// The values of a loaded attribute, or an empty array with a warning if it was
	/// never loaded. Synchronous: this only reads what is already in memory.
	godot::Array get_attribute(const godot::String &name, int owner = OWNER_POINT) const;

	/// P2.12 zero-boxing reader returning native Packed*Array (PackedVector3Array,
	/// PackedFloat32Array, PackedInt32Array, PackedStringArray, etc.) when loaded.
	godot::Variant get_attribute_packed(const godot::String &name, int owner = OWNER_POINT) const;

	/// Every point, as a selection to filter and split further.
	godot::Ref<HoudiniPointSelection> select_all();

	/// The points whose [param name] attribute equals [param value].
	godot::Ref<HoudiniPointSelection> filter_by(const godot::String &name, const godot::Variant &value);

	/// The points grouped by the value of [param name], as { value: selection }.
	godot::Dictionary split_by(const godot::String &name);

protected:
	static void _bind_methods();

private:
	friend class HoudiniPointSelection;

	godot::Array get_attribute_readonly(const godot::String &name, int owner = OWNER_POINT) const;

	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> my_cache;
	HAPI_NodeId my_node_id = -1;
};

/// A set of points of a [HoudiniPointOutput], as an index list.
///
/// Filtering and splitting produce new selections without copying any attribute
/// data; only get_points() assembles values, and only for the points it holds.
class HoudiniPointSelection : public godot::RefCounted
{
	GDCLASS(HoudiniPointSelection, godot::RefCounted)

public:
	HoudiniPointSelection() = default;

	void setup(const godot::Ref<HoudiniPointOutput> &output, const std::vector<int> &indices);

	/// How many points this selection holds.
	int size() const;

	/// The point indices, for callers that want to do their own indexing.
	godot::PackedInt32Array get_indices() const;

	/// The subset whose [param name] attribute equals [param value].
	godot::Ref<HoudiniPointSelection> filter_by(const godot::String &name, const godot::Variant &value);

	/// This selection grouped by the value of [param name], as { value: selection }.
	/// Points the attribute is not set on land under a null key, and an attribute the
	/// HDA does not have at all yields one null-keyed group holding everything.
	godot::Dictionary split_by(const godot::String &name);

	/// The named attributes for the points in this selection, as { name: values },
	/// always including P. This is the point where data crosses into GDScript.
	godot::Dictionary get_points(const godot::PackedStringArray &names = godot::PackedStringArray());

protected:
	static void _bind_methods();

private:
	godot::Ref<HoudiniPointOutput> my_output;
	std::vector<int> my_indices;
};

class HoudiniSurfaceSelection;

/// A cooked node's surface output, queried from GDScript.
///
/// The surface counterpart of [HoudiniPointOutput]: where that one selects points, this
/// selects primitives and turns a group of them into a Godot surface array.
/// [codeblock]
/// var surfaces = await _await_task(asset_node.get_surface_output(["N", "uv"]))
/// await _await_task(surfaces.load_attributes(["godot_mesh_instance", "godot_material"]))
///
/// for instance_name in surfaces.split_by("godot_mesh_instance"):
///     for material in group.split_by("godot_material"):
///         var surface = by_material[material].get_surface(["godot_lod"])
///         # surface["surface_array"] goes straight into ArrayMesh.add_surface_from_arrays
/// [/codeblock]
///
/// The mesh data - the vertex list and the point attributes - is read once for the
/// whole part; each group only compacts the points its own primitives use, and only
/// when get_surface() is called.
class HoudiniSurfaceOutput : public godot::RefCounted
{
	GDCLASS(HoudiniSurfaceOutput, godot::RefCounted)

public:
	/// Who an attribute belongs to, mirroring HAPI_AttributeOwner.
	enum Owner
	{
		OWNER_VERTEX = HAPI_ATTROWNER_VERTEX,
		OWNER_POINT = HAPI_ATTROWNER_POINT,
		OWNER_PRIM = HAPI_ATTROWNER_PRIM,
		OWNER_DETAIL = HAPI_ATTROWNER_DETAIL,
	};

	HoudiniSurfaceOutput() = default;

	/// Built by HoudiniAssetNode::get_surface_output(); not meant to be constructed by hand.
	/// Reads the primitive and vertex lists plus the named point attributes, so it
	/// must run on the worker thread.
	bool setup(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id, const godot::PackedStringArray &point_attribs);

	/// Same as setup(), targeting a specific mesh part (enables multi-part extraction).
	bool setup_part(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id, const HAPI_PartInfo &part,
			const godot::PackedStringArray &point_attribs);

	/// Whether the cook produced a mesh part with faces.
	bool is_valid() const;

	/// Houdini part ID backing this surface output, or -1 if invalid.
	int get_part_id() const;

	/// Number of primitives in the output.
	int get_primitive_count() const;

	/// Number of points in the mesh part.
	int get_point_count() const;

	/// Number of face-corner vertices in the mesh part.
	int get_vertex_count() const;

	/// Names of every attribute of [param owner] (defaults to OWNER_PRIM), available without loading values.
	godot::PackedStringArray get_attribute_names(int owner = OWNER_PRIM) const;

	/// Whether an attribute of that name and owner exists.
	bool has_attribute(const godot::String &name, int owner = OWNER_PRIM) const;

	/// The attribute names starting with [param prefix] for [param owner].
	godot::PackedStringArray get_attribute_names_with_prefix(const godot::String &prefix, int owner = OWNER_PRIM) const;

	/// Reads attributes of [param owner] so filtering, splitting and get_surface() can use them.
	godot::Ref<HoudiniTask> load_attributes(const godot::PackedStringArray &names, int owner = OWNER_PRIM);

	/// P2.12 zero-boxing preload: loads attributes directly as contiguous Packed*Array buffers.
	godot::Ref<HoudiniTask> load_attributes_packed(const godot::PackedStringArray &names, int owner = OWNER_PRIM);

	/// Synchronous worker-only preload, for use inside an existing task.
	void load_attributes_now(const godot::PackedStringArray &names, int owner = OWNER_PRIM);

	/// The values of a loaded attribute of [param owner].
	godot::Array get_attribute(const godot::String &name, int owner = OWNER_PRIM) const;

	/// P2.12 zero-boxing reader returning native Packed*Array when loaded.
	godot::Variant get_attribute_packed(const godot::String &name, int owner = OWNER_PRIM) const;

	/// Every primitive, as a selection to filter and split further.
	godot::Ref<HoudiniSurfaceSelection> select_all();

	/// The primitives whose [param name] attribute equals [param value].
	godot::Ref<HoudiniSurfaceSelection> filter_by(const godot::String &name, const godot::Variant &value);

	/// The primitives grouped by the value of [param name], as { value: selection }.
	godot::Dictionary split_by(const godot::String &name);

	/// Names of primitive groups present on this mesh part (e.g. collision_geo*, trigger).
	godot::PackedStringArray get_prim_groups() const;

	/// Per-primitive membership flags (0/1) for [param group_name], or empty if missing.
	godot::PackedInt32Array get_prim_group_membership(const godot::String &group_name) const;

protected:
	static void _bind_methods();

private:
	friend class HoudiniSurfaceSelection;

	godot::Array get_attribute_readonly(const godot::String &name, int owner = OWNER_PRIM) const;

	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> my_cache;
	HAPI_NodeId my_node_id = -1;
	HAPI_PartInfo my_part{};
	bool my_valid = false;

	// Read once for the whole part and shared by every group.
	godot::Array my_prims; // One Vector2i(first vertex, vertex count) per primitive.
	godot::Array my_vertex_point_indices;
	godot::Dictionary my_point_attrs;
	godot::PackedStringArray my_prim_group_names;
	godot::Dictionary my_prim_group_memberships; // group_name -> PackedInt32Array

	void load_prim_groups_now();
};

/// A set of primitives of a [HoudiniSurfaceOutput].
///
/// Like [HoudiniPointSelection], a selection is a list of indices: filtering and
/// splitting cost nothing but the indices, and only get_surface() assembles data.
class HoudiniSurfaceSelection : public godot::RefCounted
{
	GDCLASS(HoudiniSurfaceSelection, godot::RefCounted)

public:
	HoudiniSurfaceSelection() = default;

	void setup(const godot::Ref<HoudiniSurfaceOutput> &surfaces, const std::vector<int> &indices);

	/// How many primitives this selection holds.
	int size() const;

	/// The primitive indices.
	godot::PackedInt32Array get_indices() const;

	/// The subset whose [param name] attribute equals [param value].
	godot::Ref<HoudiniSurfaceSelection> filter_by(const godot::String &name, const godot::Variant &value);

	/// This selection grouped by the value of [param name], as { value: selection }.
	godot::Dictionary split_by(const godot::String &name);

	/// Builds the Godot surface for these primitives, as
	/// [code]{ "surface_array": [...], <requested attributes>: [...] }[/code].
	/// The attribute arrays hold one value per primitive in this selection.
	godot::Dictionary get_surface(const godot::PackedStringArray &read_attribs = godot::PackedStringArray());

protected:
	static void _bind_methods();

private:
	godot::Ref<HoudiniSurfaceOutput> my_surfaces;
	std::vector<int> my_indices;
};

} // namespace GodotHAPI

VARIANT_ENUM_CAST(GodotHAPI::HoudiniPointOutput::Owner);
VARIANT_ENUM_CAST(GodotHAPI::HoudiniSurfaceOutput::Owner);

#endif // GODOT_HAPI_GEO_OUTPUT_H
