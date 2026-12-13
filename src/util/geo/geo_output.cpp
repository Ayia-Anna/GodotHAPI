#include "util/geo/geo_output.h"

#include "houdini_engine.h"
#include "util/geo/fetch_surfaces.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/task/task_helpers.h"

#include <cstring>

namespace GodotHAPI
{
namespace
{
HAPI_AttributeOwner to_hapi_owner(int owner)
{
	switch (owner)
	{
		case HoudiniPointOutput::OWNER_VERTEX:
		case HoudiniPointOutput::OWNER_POINT:
		case HoudiniPointOutput::OWNER_PRIM:
		case HoudiniPointOutput::OWNER_DETAIL:
			return static_cast<HAPI_AttributeOwner>(owner);
		default:
			return HAPI_ATTROWNER_POINT;
	}
}

// Groups selection indices by attribute value in O(N) time without triggering
// Godot PackedInt32Array Copy-On-Write reallocations inside a Dictionary.
struct GroupedIndices
{
	std::vector<godot::Variant> keys;
	std::vector<std::vector<int>> buckets;
};

GroupedIndices group_indices_by_value(const std::vector<int> &indices, const godot::Array &values)
{
	GroupedIndices out;
	godot::Dictionary key_to_bucket;
	const int val_size = values.size();

	for (const int index : indices)
	{
		const godot::Variant key = index < val_size ? values[index] : godot::Variant();
		const godot::Variant slot_var = key_to_bucket.get(key, -1);
		int bucket_idx = static_cast<int>(slot_var);
		if (bucket_idx < 0)
		{
			bucket_idx = static_cast<int>(out.buckets.size());
			key_to_bucket[key] = bucket_idx;
			out.keys.push_back(key);
			out.buckets.emplace_back();
		}
		out.buckets[static_cast<size_t>(bucket_idx)].push_back(index);
	}

	return out;
}

godot::PackedInt32Array pack_indices(const std::vector<int> &indices)
{
	godot::PackedInt32Array packed;
	if (!indices.empty())
	{
		packed.resize(static_cast<int64_t>(indices.size()));
		static_assert(sizeof(int) == sizeof(int32_t), "int must match int32_t");
		std::memcpy(packed.ptrw(), indices.data(), indices.size() * sizeof(int32_t));
	}
	return packed;
}
} // namespace

// ─────────────────────────────────────────────
// HoudiniPointOutput
// ─────────────────────────────────────────────

void HoudiniPointOutput::setup(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id)
{
	my_cache = cache;
	my_node_id = node_id;
	if (is_valid())
	{
		// get_points() always includes P, even without explicit attribute requests.
		my_cache->attribute(*my_cache->points_part(), HAPI_ATTROWNER_POINT, "P");
		for (int owner = HAPI_ATTROWNER_VERTEX; owner < HAPI_ATTROWNER_MAX; ++owner)
		{
			my_cache->attribute_names(*my_cache->points_part(), static_cast<HAPI_AttributeOwner>(owner));
		}
	}
}

bool HoudiniPointOutput::is_valid() const { return my_cache != nullptr && my_cache->points_part() != nullptr; }

int HoudiniPointOutput::get_point_count() const
{
	if (!is_valid())
	{
		return 0;
	}
	return my_cache->points_part()->pointCount;
}

godot::PackedStringArray HoudiniPointOutput::get_attribute_names(int owner) const
{
	if (!is_valid())
	{
		return godot::PackedStringArray();
	}
	return my_cache->cached_attribute_names(*my_cache->points_part(), to_hapi_owner(owner));
}

bool HoudiniPointOutput::has_attribute(const godot::String &name, int owner) const { return get_attribute_names(owner).has(name); }

godot::PackedStringArray HoudiniPointOutput::get_attribute_names_with_prefix(const godot::String &prefix, int owner) const
{
	const godot::PackedStringArray names = get_attribute_names(owner);
	godot::PackedStringArray matching;
	for (int i = 0; i < names.size(); ++i)
	{
		if (names[i].begins_with(prefix))
		{
			matching.append(names[i]);
		}
	}
	return matching;
}

godot::Ref<HoudiniTask> HoudiniPointOutput::load_attributes(const godot::PackedStringArray &names, int owner)
{
	if (!is_valid())
	{
		return GodotHAPI::Util::Task::make_noop("load_attributes (no geometry)", my_node_id);
	}

	// Captured by value: the task runs on the worker thread and must not depend on
	// this object still being alive when it gets there.
	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = my_cache;
	const HAPI_AttributeOwner hapi_owner = to_hapi_owner(owner);

	return GodotHAPI::Util::Task::submit("load_attributes", my_node_id,
			[cache, names, hapi_owner](HoudiniSessionManager *) -> godot::Variant
			{
				const HAPI_PartInfo *part = cache->points_part();
				if (part == nullptr)
				{
					return godot::Variant();
				}
				for (int i = 0; i < names.size(); ++i)
				{
					cache->attribute(*part, hapi_owner, names[i]);
				}
				return godot::Variant();
			});
}

godot::Ref<HoudiniTask> HoudiniPointOutput::load_attributes_packed(const godot::PackedStringArray &names, int owner)
{
	if (!is_valid())
	{
		return GodotHAPI::Util::Task::make_noop("load_attributes_packed (no points)", my_node_id);
	}

	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = my_cache;
	const HAPI_PartInfo part = *my_cache->points_part();
	const HAPI_AttributeOwner hapi_owner = to_hapi_owner(owner);

	return GodotHAPI::Util::Task::submit("load_attributes_packed", my_node_id,
			[cache, part, names, hapi_owner](HoudiniSessionManager *) -> godot::Variant
			{
				for (int i = 0; i < names.size(); ++i)
				{
					cache->attribute_packed(part, hapi_owner, names[i]);
				}
				return godot::Variant();
			});
}

void HoudiniPointOutput::load_attributes_now(const godot::PackedStringArray &names, int owner)
{
	if (!is_valid())
	{
		return;
	}
	const HAPI_PartInfo *part = my_cache->points_part();
	for (int i = 0; i < names.size(); ++i)
	{
		my_cache->attribute(*part, to_hapi_owner(owner), names[i]);
	}
}

godot::Array HoudiniPointOutput::get_attribute(const godot::String &name, int owner) const
{
	if (!is_valid())
	{
		return godot::Array();
	}

	if (!has_attribute(name, owner))
	{
		return godot::Array();
	}

	return my_cache->cached_attribute(*my_cache->points_part(), to_hapi_owner(owner), name);
}

godot::Variant HoudiniPointOutput::get_attribute_packed(const godot::String &name, int owner) const
{
	if (!is_valid() || !has_attribute(name, owner))
	{
		return godot::Variant();
	}
	return my_cache->cached_attribute_packed(*my_cache->points_part(), to_hapi_owner(owner), name);
}

godot::Array HoudiniPointOutput::get_attribute_readonly(const godot::String &name, int owner) const
{
	if (!is_valid() || !has_attribute(name, owner))
	{
		return godot::Array();
	}
	return my_cache->cached_attribute_readonly(*my_cache->points_part(), to_hapi_owner(owner), name);
}

godot::Ref<HoudiniPointSelection> HoudiniPointOutput::select_all()
{
	std::vector<int> indices;
	const int count = get_point_count();
	indices.reserve(count);
	for (int i = 0; i < count; ++i)
	{
		indices.push_back(i);
	}

	godot::Ref<HoudiniPointSelection> selection;
	selection.instantiate();
	selection->setup(godot::Ref<HoudiniPointOutput>(this), indices);
	return selection;
}

godot::Ref<HoudiniPointSelection> HoudiniPointOutput::filter_by(const godot::String &name, const godot::Variant &value) { return select_all()->filter_by(name, value); }

godot::Dictionary HoudiniPointOutput::split_by(const godot::String &name) { return select_all()->split_by(name); }

void HoudiniPointOutput::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("is_valid"), &HoudiniPointOutput::is_valid);
	godot::ClassDB::bind_method(godot::D_METHOD("get_point_count"), &HoudiniPointOutput::get_point_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_names", "owner"), &HoudiniPointOutput::get_attribute_names, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("has_attribute", "name", "owner"), &HoudiniPointOutput::has_attribute, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_names_with_prefix", "prefix", "owner"), &HoudiniPointOutput::get_attribute_names_with_prefix,
			DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("load_attributes", "names", "owner"), &HoudiniPointOutput::load_attributes, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("load_attributes_packed", "names", "owner"), &HoudiniPointOutput::load_attributes_packed, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute", "name", "owner"), &HoudiniPointOutput::get_attribute, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_packed", "name", "owner"), &HoudiniPointOutput::get_attribute_packed, DEFVAL(OWNER_POINT));
	godot::ClassDB::bind_method(godot::D_METHOD("select_all"), &HoudiniPointOutput::select_all);
	godot::ClassDB::bind_method(godot::D_METHOD("filter_by", "name", "value"), &HoudiniPointOutput::filter_by);
	godot::ClassDB::bind_method(godot::D_METHOD("split_by", "name"), &HoudiniPointOutput::split_by);

	BIND_ENUM_CONSTANT(OWNER_VERTEX);
	BIND_ENUM_CONSTANT(OWNER_POINT);
	BIND_ENUM_CONSTANT(OWNER_PRIM);
	BIND_ENUM_CONSTANT(OWNER_DETAIL);
}

// ─────────────────────────────────────────────
// HoudiniPointSelection
// ─────────────────────────────────────────────

void HoudiniPointSelection::setup(const godot::Ref<HoudiniPointOutput> &output, const std::vector<int> &indices)
{
	my_output = output;
	my_indices = indices;
}

int HoudiniPointSelection::size() const { return static_cast<int>(my_indices.size()); }

godot::PackedInt32Array HoudiniPointSelection::get_indices() const { return pack_indices(my_indices); }

godot::Ref<HoudiniPointSelection> HoudiniPointSelection::filter_by(const godot::String &name, const godot::Variant &value)
{
	godot::Ref<HoudiniPointSelection> selection;
	selection.instantiate();

	if (my_output.is_null())
	{
		return selection;
	}

	const godot::Array values = my_output->get_attribute_readonly(name, HoudiniPointOutput::OWNER_POINT);
	if (values.is_empty())
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::OUTPUT,
				godot::String("Cannot filter by '") + name + "': the attribute is missing or was not loaded. Call load_attributes([\"" + name + "\"]) first.");
		return selection;
	}

	std::vector<int> filtered;
	for (const int index : my_indices)
	{
		if (index < values.size() && values[index] == value)
		{
			filtered.push_back(index);
		}
	}

	selection->setup(my_output, filtered);
	return selection;
}

godot::Dictionary HoudiniPointSelection::split_by(const godot::String &name)
{
	godot::Dictionary groups;
	if (my_output.is_null())
	{
		return groups;
	}

	// An HDA that does not set the split attribute at all is not an error: the
	// points simply form one unnamed group, which is what the handlers expect when
	// they see a null key. Not having loaded an attribute that does exist is a
	// mistake worth saying out loud.
	const godot::Array values = my_output->get_attribute_readonly(name, HoudiniPointOutput::OWNER_POINT);
	if (values.is_empty())
	{
		if (my_output->has_attribute(name, HoudiniPointOutput::OWNER_POINT))
		{
			GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::OUTPUT,
					godot::String("Cannot split by '") + name + "': it was not loaded. Call load_attributes([\"" + name + "\"]) first.");
		}
		groups[godot::Variant()] = godot::Ref<HoudiniPointSelection>(this);
		return groups;
	}

	const GroupedIndices grouped = group_indices_by_value(my_indices, values);
	for (size_t i = 0; i < grouped.keys.size(); ++i)
	{
		godot::Ref<HoudiniPointSelection> selection;
		selection.instantiate();
		selection->setup(my_output, grouped.buckets[i]);
		groups[grouped.keys[i]] = selection;
	}

	return groups;
}

godot::Dictionary HoudiniPointSelection::get_points(const godot::PackedStringArray &names)
{
	godot::Dictionary points;
	if (my_output.is_null())
	{
		return points;
	}

	godot::PackedStringArray wanted = names;
	if (!wanted.has("P"))
	{
		wanted.append("P");
	}

	for (int n = 0; n < wanted.size(); ++n)
	{
		const godot::String name = wanted[n];
		const godot::Array values = my_output->get_attribute_readonly(name, HoudiniPointOutput::OWNER_POINT);
		if (values.is_empty())
		{
			continue;
		}

		godot::Array selected;
		selected.resize(static_cast<int>(my_indices.size()));
		for (size_t i = 0; i < my_indices.size(); ++i)
		{
			const int index = my_indices[i];
			selected[static_cast<int>(i)] = index < values.size() ? values[index] : godot::Variant();
		}
		points[name] = selected;
	}

	return points;
}

void HoudiniPointSelection::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("size"), &HoudiniPointSelection::size);
	godot::ClassDB::bind_method(godot::D_METHOD("get_indices"), &HoudiniPointSelection::get_indices);
	godot::ClassDB::bind_method(godot::D_METHOD("filter_by", "name", "value"), &HoudiniPointSelection::filter_by);
	godot::ClassDB::bind_method(godot::D_METHOD("split_by", "name"), &HoudiniPointSelection::split_by);
	godot::ClassDB::bind_method(godot::D_METHOD("get_points", "names"), &HoudiniPointSelection::get_points, DEFVAL(godot::PackedStringArray()));
}


// ─────────────────────────────────────────────
// HoudiniSurfaceOutput
// ─────────────────────────────────────────────

bool HoudiniSurfaceOutput::setup(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id, const godot::PackedStringArray &point_attribs)
{
	my_cache = cache;
	my_node_id = node_id;
	my_valid = GodotHAPI::Util::Geo::prepare_surface_data(*cache, point_attribs, my_part, my_prims, my_vertex_point_indices, my_point_attrs);
	if (my_valid)
	{
		for (int owner = HAPI_ATTROWNER_VERTEX; owner < HAPI_ATTROWNER_MAX; ++owner)
		{
			my_cache->attribute_names(my_part, static_cast<HAPI_AttributeOwner>(owner));
		}
		load_prim_groups_now();
	}
	return my_valid;
}

bool HoudiniSurfaceOutput::setup_part(const std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> &cache, HAPI_NodeId node_id, const HAPI_PartInfo &part,
		const godot::PackedStringArray &point_attribs)
{
	my_cache = cache;
	my_node_id = node_id;
	my_part = part;
	my_valid = GodotHAPI::Util::Geo::prepare_surface_data_for_part(*cache, my_part, point_attribs, my_prims, my_vertex_point_indices, my_point_attrs);
	if (my_valid)
	{
		for (int owner = HAPI_ATTROWNER_VERTEX; owner < HAPI_ATTROWNER_MAX; ++owner)
		{
			my_cache->attribute_names(my_part, static_cast<HAPI_AttributeOwner>(owner));
		}
		load_prim_groups_now();
	}
	return my_valid;
}

void HoudiniSurfaceOutput::load_prim_groups_now()
{
	my_prim_group_names = godot::PackedStringArray();
	my_prim_group_memberships.clear();
	if (!my_valid || !my_cache)
	{
		return;
	}
	const HAPI_GeoInfo &geo_info = my_cache->geo_info();
	const int group_count = geo_info.primitiveGroupCount;
	if (group_count <= 0 || my_part.faceCount <= 0)
	{
		return;
	}

	const HAPI_Session *session = my_cache->session();
	std::vector<HAPI_StringHandle> handles(static_cast<size_t>(group_count));
	if (HoudiniApi::GetGroupNames(session, geo_info.nodeId, HAPI_GROUPTYPE_PRIM, handles.data(), group_count) != HAPI_RESULT_SUCCESS)
	{
		return;
	}

	my_prim_group_names = GodotHAPI::Util::Hapi::get_strings_batch_packed(session, handles.data(), group_count);
	std::vector<int> membership(static_cast<size_t>(my_part.faceCount));
	for (int i = 0; i < my_prim_group_names.size(); ++i)
	{
		const godot::String gname = my_prim_group_names[i];
		if (gname.is_empty())
		{
			continue;
		}
		const godot::CharString gname_cs = gname.utf8();
		HAPI_Bool all_equal = false;
		if (HoudiniApi::GetGroupMembership(session, geo_info.nodeId, my_part.id, HAPI_GROUPTYPE_PRIM, gname_cs.get_data(), &all_equal, membership.data(), 0,
					my_part.faceCount) == HAPI_RESULT_SUCCESS)
		{
			godot::PackedInt32Array packed;
			packed.resize(my_part.faceCount);
			int32_t *dst = packed.ptrw();
			for (int f = 0; f < my_part.faceCount; ++f)
			{
				dst[f] = membership[static_cast<size_t>(f)];
			}
			my_prim_group_memberships[gname] = packed;
		}
	}
}

godot::PackedStringArray HoudiniSurfaceOutput::get_prim_groups() const { return my_prim_group_names; }

godot::PackedInt32Array HoudiniSurfaceOutput::get_prim_group_membership(const godot::String &group_name) const
{
	if (!my_prim_group_memberships.has(group_name))
	{
		return godot::PackedInt32Array();
	}
	return my_prim_group_memberships[group_name];
}

bool HoudiniSurfaceOutput::is_valid() const { return my_valid; }

int HoudiniSurfaceOutput::get_part_id() const { return my_valid ? static_cast<int>(my_part.id) : -1; }

int HoudiniSurfaceOutput::get_primitive_count() const { return my_valid ? my_prims.size() : 0; }

int HoudiniSurfaceOutput::get_point_count() const { return my_valid ? my_part.pointCount : 0; }

int HoudiniSurfaceOutput::get_vertex_count() const { return my_valid ? my_part.vertexCount : 0; }

godot::PackedStringArray HoudiniSurfaceOutput::get_attribute_names(int owner) const
{
	if (!my_valid)
	{
		return godot::PackedStringArray();
	}
	return my_cache->cached_attribute_names(my_part, to_hapi_owner(owner));
}

bool HoudiniSurfaceOutput::has_attribute(const godot::String &name, int owner) const { return get_attribute_names(owner).has(name); }

godot::PackedStringArray HoudiniSurfaceOutput::get_attribute_names_with_prefix(const godot::String &prefix, int owner) const
{
	const godot::PackedStringArray names = get_attribute_names(owner);
	godot::PackedStringArray matching;
	for (int i = 0; i < names.size(); ++i)
	{
		if (names[i].begins_with(prefix))
		{
			matching.append(names[i]);
		}
	}
	return matching;
}

godot::Ref<HoudiniTask> HoudiniSurfaceOutput::load_attributes(const godot::PackedStringArray &names, int owner)
{
	if (!my_valid)
	{
		return GodotHAPI::Util::Task::make_noop("load_attributes (no surfaces)", my_node_id);
	}

	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = my_cache;
	const HAPI_PartInfo part = my_part;
	const HAPI_AttributeOwner hapi_owner = to_hapi_owner(owner);

	return GodotHAPI::Util::Task::submit("load_attributes", my_node_id,
			[cache, part, names, hapi_owner](HoudiniSessionManager *) -> godot::Variant
			{
				for (int i = 0; i < names.size(); ++i)
				{
					cache->attribute(part, hapi_owner, names[i]);
				}
				return godot::Variant();
			});
}

godot::Ref<HoudiniTask> HoudiniSurfaceOutput::load_attributes_packed(const godot::PackedStringArray &names, int owner)
{
	if (!my_valid)
	{
		return GodotHAPI::Util::Task::make_noop("load_attributes_packed (no surfaces)", my_node_id);
	}

	std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = my_cache;
	const HAPI_PartInfo part = my_part;
	const HAPI_AttributeOwner hapi_owner = to_hapi_owner(owner);

	return GodotHAPI::Util::Task::submit("load_attributes_packed", my_node_id,
			[cache, part, names, hapi_owner](HoudiniSessionManager *) -> godot::Variant
			{
				for (int i = 0; i < names.size(); ++i)
				{
					cache->attribute_packed(part, hapi_owner, names[i]);
				}
				return godot::Variant();
			});
}

void HoudiniSurfaceOutput::load_attributes_now(const godot::PackedStringArray &names, int owner)
{
	if (!my_valid)
	{
		return;
	}
	const HAPI_AttributeOwner hapi_owner = to_hapi_owner(owner);
	for (int i = 0; i < names.size(); ++i)
	{
		my_cache->attribute(my_part, hapi_owner, names[i]);
	}
}

godot::Array HoudiniSurfaceOutput::get_attribute(const godot::String &name, int owner) const
{
	if (!my_valid || !has_attribute(name, owner))
	{
		return godot::Array();
	}
	return my_cache->cached_attribute(my_part, to_hapi_owner(owner), name);
}

godot::Variant HoudiniSurfaceOutput::get_attribute_packed(const godot::String &name, int owner) const
{
	if (!my_valid || !has_attribute(name, owner))
	{
		return godot::Variant();
	}
	return my_cache->cached_attribute_packed(my_part, to_hapi_owner(owner), name);
}

godot::Array HoudiniSurfaceOutput::get_attribute_readonly(const godot::String &name, int owner) const
{
	if (!my_valid || !has_attribute(name, owner))
	{
		return godot::Array();
	}
	return my_cache->cached_attribute_readonly(my_part, to_hapi_owner(owner), name);
}

godot::Ref<HoudiniSurfaceSelection> HoudiniSurfaceOutput::select_all()
{
	std::vector<int> indices;
	const int count = get_primitive_count();
	indices.reserve(count);
	for (int i = 0; i < count; ++i)
	{
		indices.push_back(i);
	}

	godot::Ref<HoudiniSurfaceSelection> selection;
	selection.instantiate();
	selection->setup(godot::Ref<HoudiniSurfaceOutput>(this), indices);
	return selection;
}

godot::Ref<HoudiniSurfaceSelection> HoudiniSurfaceOutput::filter_by(const godot::String &name, const godot::Variant &value)
{
	return select_all()->filter_by(name, value);
}

godot::Dictionary HoudiniSurfaceOutput::split_by(const godot::String &name) { return select_all()->split_by(name); }

void HoudiniSurfaceOutput::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("is_valid"), &HoudiniSurfaceOutput::is_valid);
	godot::ClassDB::bind_method(godot::D_METHOD("get_part_id"), &HoudiniSurfaceOutput::get_part_id);
	godot::ClassDB::bind_method(godot::D_METHOD("get_primitive_count"), &HoudiniSurfaceOutput::get_primitive_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_point_count"), &HoudiniSurfaceOutput::get_point_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_vertex_count"), &HoudiniSurfaceOutput::get_vertex_count);
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_names", "owner"), &HoudiniSurfaceOutput::get_attribute_names, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("has_attribute", "name", "owner"), &HoudiniSurfaceOutput::has_attribute, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_names_with_prefix", "prefix", "owner"), &HoudiniSurfaceOutput::get_attribute_names_with_prefix,
			DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("load_attributes", "names", "owner"), &HoudiniSurfaceOutput::load_attributes, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("load_attributes_packed", "names", "owner"), &HoudiniSurfaceOutput::load_attributes_packed, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute", "name", "owner"), &HoudiniSurfaceOutput::get_attribute, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("get_attribute_packed", "name", "owner"), &HoudiniSurfaceOutput::get_attribute_packed, DEFVAL(OWNER_PRIM));
	godot::ClassDB::bind_method(godot::D_METHOD("select_all"), &HoudiniSurfaceOutput::select_all);
	godot::ClassDB::bind_method(godot::D_METHOD("filter_by", "name", "value"), &HoudiniSurfaceOutput::filter_by);
	godot::ClassDB::bind_method(godot::D_METHOD("split_by", "name"), &HoudiniSurfaceOutput::split_by);
	godot::ClassDB::bind_method(godot::D_METHOD("get_prim_groups"), &HoudiniSurfaceOutput::get_prim_groups);
	godot::ClassDB::bind_method(godot::D_METHOD("get_prim_group_membership", "group_name"), &HoudiniSurfaceOutput::get_prim_group_membership);

	BIND_ENUM_CONSTANT(OWNER_VERTEX);
	BIND_ENUM_CONSTANT(OWNER_POINT);
	BIND_ENUM_CONSTANT(OWNER_PRIM);
	BIND_ENUM_CONSTANT(OWNER_DETAIL);
}

// ─────────────────────────────────────────────
// HoudiniSurfaceSelection
// ─────────────────────────────────────────────

void HoudiniSurfaceSelection::setup(const godot::Ref<HoudiniSurfaceOutput> &surfaces, const std::vector<int> &indices)
{
	my_surfaces = surfaces;
	my_indices = indices;
}

int HoudiniSurfaceSelection::size() const { return static_cast<int>(my_indices.size()); }

godot::PackedInt32Array HoudiniSurfaceSelection::get_indices() const { return pack_indices(my_indices); }

godot::Ref<HoudiniSurfaceSelection> HoudiniSurfaceSelection::filter_by(const godot::String &name, const godot::Variant &value)
{
	godot::Ref<HoudiniSurfaceSelection> selection;
	selection.instantiate();
	if (my_surfaces.is_null())
	{
		return selection;
	}

	const godot::Array values = my_surfaces->get_attribute_readonly(name);
	if (values.is_empty())
	{
		GodotHAPI::Util::Log::warning(GodotHAPI::Util::Log::Category::OUTPUT,
				godot::String("Cannot filter surfaces by '") + name + "': the attribute is missing or was not loaded.");
		return selection;
	}

	std::vector<int> filtered;
	for (const int index : my_indices)
	{
		if (index < values.size() && values[index] == value)
		{
			filtered.push_back(index);
		}
	}

	selection->setup(my_surfaces, filtered);
	return selection;
}

godot::Dictionary HoudiniSurfaceSelection::split_by(const godot::String &name)
{
	godot::Dictionary groups;
	if (my_surfaces.is_null())
	{
		return groups;
	}

	// As with points, an attribute the HDA never sets groups everything under one
	// null key rather than losing the primitives.
	const godot::Array values = my_surfaces->get_attribute_readonly(name);
	if (values.is_empty())
	{
		if (my_surfaces->has_attribute(name))
		{
			GodotHAPI::Util::Log::warning(
					GodotHAPI::Util::Log::Category::OUTPUT, godot::String("Cannot split surfaces by '") + name + "': it was not loaded.");
		}
		groups[godot::Variant()] = godot::Ref<HoudiniSurfaceSelection>(this);
		return groups;
	}

	const GroupedIndices grouped = group_indices_by_value(my_indices, values);
	for (size_t i = 0; i < grouped.keys.size(); ++i)
	{
		godot::Ref<HoudiniSurfaceSelection> selection;
		selection.instantiate();
		selection->setup(my_surfaces, grouped.buckets[i]);
		groups[grouped.keys[i]] = selection;
	}

	return groups;
}

godot::Dictionary HoudiniSurfaceSelection::get_surface(const godot::PackedStringArray &read_attribs)
{
	godot::Dictionary surface;
	if (my_surfaces.is_null() || !my_surfaces->is_valid() || my_indices.empty())
	{
		return surface;
	}

	// modify_base_entries() works on a leaf holding "ids" indexing into a primitive
	// array, so hand it exactly this selection's primitives and 0..n-1.
	godot::Array selected_prims;
	godot::Array ids;
	selected_prims.resize(static_cast<int>(my_indices.size()));
	ids.resize(static_cast<int>(my_indices.size()));
	for (size_t i = 0; i < my_indices.size(); ++i)
	{
		selected_prims[static_cast<int>(i)] = my_surfaces->my_prims[my_indices[i]];
		ids[static_cast<int>(i)] = static_cast<int>(i);
	}
	surface["ids"] = ids;

	// Attribute values are indexed by primitive, so they are picked out by the
	// original primitive index rather than by position in this selection.
	for (int i = 0; i < read_attribs.size(); ++i)
	{
		const godot::String name = read_attribs[i];
		const godot::Array values = my_surfaces->get_attribute_readonly(name);
		if (values.is_empty())
		{
			continue;
		}

		godot::Array selected;
		selected.resize(static_cast<int>(my_indices.size()));
		for (size_t j = 0; j < my_indices.size(); ++j)
		{
			const int index = my_indices[j];
			selected[static_cast<int>(j)] = index < values.size() ? values[index] : godot::Variant();
		}
		surface[name] = selected;
	}

	GodotHAPI::Util::Geo::modify_base_entries(surface, my_surfaces->my_vertex_point_indices, my_surfaces->my_point_attrs, selected_prims);
	surface.erase("ids");
	return surface;
}

void HoudiniSurfaceSelection::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("size"), &HoudiniSurfaceSelection::size);
	godot::ClassDB::bind_method(godot::D_METHOD("get_indices"), &HoudiniSurfaceSelection::get_indices);
	godot::ClassDB::bind_method(godot::D_METHOD("filter_by", "name", "value"), &HoudiniSurfaceSelection::filter_by);
	godot::ClassDB::bind_method(godot::D_METHOD("split_by", "name"), &HoudiniSurfaceSelection::split_by);
	godot::ClassDB::bind_method(godot::D_METHOD("get_surface", "read_attribs"), &HoudiniSurfaceSelection::get_surface, DEFVAL(godot::PackedStringArray()));
}

} // namespace GodotHAPI
