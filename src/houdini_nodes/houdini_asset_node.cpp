#include "houdini_nodes/houdini_asset_node.h"

#include "houdini_engine.h"
#include "util/geo/fetch_curves.h"
#include "util/geo/fetch_heightfields.h"
#include "util/geo/fetch_points.h"
#include "util/geo/fetch_surfaces.h"
#include "util/geo/geo_cache.h"
#include "util/geo/geo_output.h"
#include "util/geo/input.h"
#include "util/geo/output.h"
#include "util/houdini_enums.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/parm/get_parms.h"
#include "util/parm/presets.h"
#include "util/parm/set_parms.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>

#include <algorithm>

using GodotHAPI::Util::Task::fail;
using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::submit;
using GodotHAPI::Util::Task::submit_failable;

namespace GodotHAPI
{

namespace
{
bool read_hda_memory_buffer_on_main_thread(const godot::String &resolved_path, bool load_from_memory, godot::PackedByteArray &out_buffer, godot::String &out_error)
{
	out_buffer.clear();
	out_error = "";
	if (!load_from_memory)
	{
		return true;
	}
	if (godot::DirAccess::dir_exists_absolute(resolved_path))
	{
		// Expanded HDA directories are loaded directly by path.
		return true;
	}
	if (!godot::FileAccess::file_exists(resolved_path))
	{
		out_error = "HDA file does not exist: " + resolved_path;
		return false;
	}
	out_buffer = godot::FileAccess::get_file_as_bytes(resolved_path);
	if (out_buffer.is_empty())
	{
		out_error = "Failed to read HDA bytes from: " + resolved_path;
		return false;
	}
	return true;
}
} // namespace

HoudiniAssetNode::HoudiniAssetNode() {}

HoudiniAssetNode::~HoudiniAssetNode() {}

godot::Ref<HoudiniTask> HoudiniAssetNode::instantiate()
{
	if (!geo_file_path.is_empty())
	{
		return load_geo_file(geo_file_path);
	}

	if (!hda_file_path.is_empty())
	{
		return load_and_instantiate_hda(hda_file_path, sub_asset_index, load_from_memory, true);
	}

	if (op_name == "")
	{
		return make_failed("Operator name not set, call set_op_name(name) or set_hda_file_path(path) first!", "Instantiate");
	}

	godot::String op = op_name;
	HAPI_NodeId nid = node_id;
	// A reference, not a raw pointer: the task runs on the worker thread and must not
	// find this node destroyed underneath it if the owning script is freed meanwhile.
	godot::Ref<HoudiniAssetNode> self = this;

	return submit("Instantiate " + op_name, nid, [self, op, nid](HoudiniSessionManager *mgr) -> godot::Variant {
		HAPI_NodeId result_id = GodotHAPI::Util::Node::instantiate_hda_from_name(mgr, op, nid);
		self->node_id = result_id;

		if (result_id >= 0)
		{
			mgr->register_node(self.ptr());
			GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Successfully instantiated HDA: " + op);
		}
		else
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Failed to instantiate HDA: " + op + " (License issue? Check if Houdini Engine has a valid license)");
		}

		return result_id;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::load_and_instantiate_hda(godot::String file_path, int p_sub_asset_index, bool p_load_from_memory, bool allow_overwrite)
{
	if (file_path.is_empty())
	{
		return make_failed("HDA file path is empty.", "Load HDA");
	}

	hda_file_path = file_path;
	sub_asset_index = p_sub_asset_index;
	load_from_memory = p_load_from_memory;
	geo_file_path = "";

	godot::String resolved_path = GodotHAPI::Util::Node::resolve_godot_path(file_path);
	godot::PackedByteArray memory_buffer;
	godot::String read_error;
	if (!read_hda_memory_buffer_on_main_thread(resolved_path, p_load_from_memory, memory_buffer, read_error))
	{
		return make_failed(read_error, "Load HDA");
	}

	godot::String existing_op = op_name;
	HAPI_NodeId nid = node_id;
	godot::Ref<HoudiniAssetNode> self = this;

	return submit_failable("Load HDA " + file_path.get_file(), nid,
			[self, resolved_path, memory_buffer, p_sub_asset_index, allow_overwrite, existing_op, nid](
					HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				HAPI_AssetLibraryId lib_id = -1;
				godot::PackedStringArray asset_names;
				godot::String error_msg;
				if (!GodotHAPI::Util::Node::load_asset_library(mgr, resolved_path, memory_buffer, allow_overwrite, lib_id, asset_names, error_msg))
				{
					fail(task, error_msg);
					return -1;
				}

				self->available_asset_names = asset_names;

				godot::String chosen_op = existing_op;
				bool existing_in_library = false;
				if (!chosen_op.is_empty())
				{
					for (int i = 0; i < asset_names.size(); ++i)
					{
						if (asset_names[i] == chosen_op)
						{
							existing_in_library = true;
							break;
						}
					}
				}
				if (!existing_in_library)
				{
					int clamped_idx = std::max(0, std::min(p_sub_asset_index, static_cast<int>(asset_names.size()) - 1));
					chosen_op = asset_names[clamped_idx];
					self->op_name = chosen_op;
				}

				HAPI_NodeId result_id = GodotHAPI::Util::Node::instantiate_hda_from_name(mgr, chosen_op, nid);
				self->node_id = result_id;
				if (result_id >= 0)
				{
					mgr->register_node(self.ptr());
					GodotHAPI::Util::Log::debug(GodotHAPI::Util::Log::Category::NODE, "Successfully loaded and instantiated HDA: " + chosen_op);
					return result_id;
				}

				fail(task, "Failed to instantiate HDA '" + chosen_op + "' from '" + resolved_path + "'.");
				return -1;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::load_geo_file(godot::String file_path)
{
	if (file_path.is_empty())
	{
		return make_failed("Geometry file path is empty.", "Load Geo File");
	}

	geo_file_path = file_path;
	hda_file_path = "";
	op_name = "Sop/file";

	godot::String resolved_path = GodotHAPI::Util::Node::resolve_godot_path(file_path);
	HAPI_NodeId nid = node_id;
	godot::Ref<HoudiniAssetNode> self = this;

	return submit_failable("Load Geo " + file_path.get_file(), nid,
			[self, resolved_path, nid](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				HAPI_NodeId result_id = GodotHAPI::Util::Node::instantiate_geo_file(mgr, resolved_path, nid);
				self->node_id = result_id;
				if (result_id >= 0)
				{
					mgr->register_node(self.ptr());
					GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::NODE, "Loaded geometry file: " + resolved_path);
					return result_id;
				}

				fail(task, "Failed to load geometry file: " + resolved_path);
				return -1;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::save_geo_to_file(godot::String file_path)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot save geometry - node not instantiated", "Save Geo File");
	}
	if (file_path.is_empty())
	{
		return make_failed("Destination geometry file path is empty.", "Save Geo File");
	}

	godot::String resolved_path = GodotHAPI::Util::Node::resolve_godot_path(file_path);
	HAPI_NodeId nid = node_id;

	return submit_failable("Save Geo " + file_path.get_file(), nid, [nid, resolved_path](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		HAPI_Session *session = mgr->get_session();
		HAPI_GeoInfo geo_info{};
		if (HoudiniApi::GetDisplayGeoInfo(session, nid, &geo_info) != HAPI_RESULT_SUCCESS)
		{
			fail(task, "Failed to get display geometry info for node " + godot::String::num_int64(nid));
			return false;
		}
		godot::CharString path_utf8 = resolved_path.utf8();
		if (HoudiniApi::SaveGeoToFile(session, geo_info.nodeId, path_utf8.get_data()) != HAPI_RESULT_SUCCESS)
		{
			fail(task, "Failed to save geometry to '" + resolved_path + "': " + GodotHAPI::Util::Hapi::get_last_error(session).c_str());
			return false;
		}
		return true;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::reload_hda(bool preserve_preset)
{
	if (!geo_file_path.is_empty())
	{
		godot::String resolved_geo = GodotHAPI::Util::Node::resolve_godot_path(geo_file_path);
		HAPI_NodeId nid = node_id;
		godot::Ref<HoudiniAssetNode> self = this;

		return submit_failable("Reload Geo " + geo_file_path.get_file(), nid,
				[self, resolved_geo, nid](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
					HAPI_NodeId result_id = GodotHAPI::Util::Node::instantiate_geo_file(mgr, resolved_geo, nid);
					self->node_id = result_id;
					if (result_id >= 0)
					{
						mgr->register_node(self.ptr());
						return result_id;
					}
					fail(task, "Failed to reload geometry file: " + resolved_geo);
					return -1;
				});
	}

	godot::String resolved_hda = GodotHAPI::Util::Node::resolve_godot_path(hda_file_path);
	godot::PackedByteArray memory_buffer;
	godot::String read_error;
	if (!resolved_hda.is_empty() && !read_hda_memory_buffer_on_main_thread(resolved_hda, load_from_memory, memory_buffer, read_error))
	{
		return make_failed(read_error, "Reload HDA");
	}

	if (resolved_hda.is_empty() && op_name.is_empty())
	{
		return make_failed("Cannot reload - neither hda_file_path nor op_name is set.", "Reload HDA");
	}

	int target_sub_idx = sub_asset_index;
	godot::String current_op = op_name;
	HAPI_NodeId nid = node_id;
	godot::Ref<HoudiniAssetNode> self = this;

	return submit_failable("Reload HDA", nid,
			[self, resolved_hda, memory_buffer, target_sub_idx, current_op, nid, preserve_preset](
					HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				godot::PackedByteArray saved_preset;
				if (preserve_preset && nid >= 0)
				{
					saved_preset = GodotHAPI::Util::Parm::get_preset(mgr, nid);
				}

				if (nid >= 0)
				{
					GodotHAPI::Util::Node::delete_node(mgr, nid);
					self->reset_node_id();
				}

				godot::String chosen_op = current_op;
				if (!resolved_hda.is_empty())
				{
					HAPI_AssetLibraryId lib_id = -1;
					godot::PackedStringArray asset_names;
					godot::String error_msg;
					if (!GodotHAPI::Util::Node::load_asset_library(mgr, resolved_hda, memory_buffer, true, lib_id, asset_names, error_msg))
					{
						fail(task, error_msg);
						return -1;
					}

					self->available_asset_names = asset_names;
					bool found = false;
					for (int i = 0; i < asset_names.size(); ++i)
					{
						if (asset_names[i] == chosen_op)
						{
							found = true;
							break;
						}
					}
					if (!found)
					{
						int clamped_idx = std::max(0, std::min(target_sub_idx, static_cast<int>(asset_names.size()) - 1));
						chosen_op = asset_names[clamped_idx];
						self->op_name = chosen_op;
					}
				}

				HAPI_NodeId new_id = GodotHAPI::Util::Node::instantiate_hda_from_name(mgr, chosen_op, -1);
				self->node_id = new_id;
				if (new_id < 0)
				{
					fail(task, "Failed to re-instantiate HDA '" + chosen_op + "' during reload.");
					return -1;
				}

				mgr->register_node(self.ptr());

				if (preserve_preset && !saved_preset.is_empty())
				{
					GodotHAPI::Util::Parm::set_preset(mgr, new_id, saved_preset);
				}

				GodotHAPI::Util::Log::info(GodotHAPI::Util::Log::Category::NODE, "Reloaded HDA: " + chosen_op);
				return new_id;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::destroy_node()
{
	HAPI_NodeId nid = node_id;
	if (nid < 0)
	{
		return GodotHAPI::Util::Task::make_noop("Destroy node (not instantiated)", -1);
	}

	godot::Ref<HoudiniAssetNode> self = this;
	return submit("Destroy node", nid, [self, nid](HoudiniSessionManager *mgr) -> godot::Variant {
		bool deleted = GodotHAPI::Util::Node::delete_node(mgr, nid);
		self->reset_node_id();
		return deleted;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::set_parm(godot::String parm_name, godot::Variant value)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot set parameter - HDA not instantiated or license issue", "Set parm");
	}

	HAPI_NodeId nid = node_id;

	return submit("Set parm " + parm_name, nid, [nid, parm_name, value](HoudiniSessionManager *mgr) -> godot::Variant {
		godot::Variant val = value;
		GodotHAPI::Util::Parm::set_parm(mgr, nid, parm_name, &val);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::set_parms_batch(godot::Dictionary parms)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot set parameters - HDA not instantiated or license issue", "Set parms batch");
	}

	HAPI_NodeId nid = node_id;

	return submit("Set parms batch", nid, [nid, parms](HoudiniSessionManager *mgr) -> godot::Variant {
		godot::Array keys = parms.keys();
		for (int i = 0; i < keys.size(); i++)
		{
			godot::String name = keys[i];
			godot::Variant val = parms[keys[i]];
			GodotHAPI::Util::Parm::set_parm_no_wait(mgr, nid, name, &val);
		}
		mgr->wait_for_ready();
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::set_preset(godot::PackedByteArray preset)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot set preset - HDA not instantiated or license issue", "Set preset");
	}

	HAPI_NodeId nid = node_id;

	return submit("Set preset", nid, [nid, preset](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Parm::set_preset(mgr, nid, preset);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::insert_multiparm_instance(int parm_id, int index)
{
	HAPI_NodeId nid = node_id;

	return submit("Insert multiparm", nid, [nid, parm_id, index](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Parm::insert_multiparm_instance(mgr, nid, parm_id, index);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::remove_multiparm_instance(int parm_id, int index)
{
	HAPI_NodeId nid = node_id;

	return submit("Remove multiparm", nid, [nid, parm_id, index](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Parm::remove_multiparm_instance(mgr, nid, parm_id, index);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_preset()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot get preset - HDA not instantiated or license issue", "Get preset");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get preset", nid, [nid](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Parm::get_preset(mgr, nid);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_parms_dict()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot get parameters - HDA not instantiated or license issue", "Get parms dict");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get parms dict", nid, [nid](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Parm::get_parm_dict(mgr, nid);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::revert_parm_to_default(godot::String parm_name, int index)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot revert parameter - HDA not instantiated or license issue", "Revert parm " + parm_name);
	}

	HAPI_NodeId nid = node_id;
	return submit_failable("Revert parm " + parm_name, nid, [nid, parm_name, index](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		if (!GodotHAPI::Util::Parm::revert_parm_to_default(mgr, nid, parm_name, index))
		{
			fail(task, "Failed to revert parameter '" + parm_name + "' to default.");
			return false;
		}
		return true;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::revert_all_parms_to_default()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot revert parameters - HDA not instantiated or license issue", "Revert all parms");
	}

	HAPI_NodeId nid = node_id;
	return submit_failable("Revert all parms", nid, [nid](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		if (!GodotHAPI::Util::Parm::revert_all_parms_to_default(mgr, nid))
		{
			fail(task, "Failed to revert all parameters to defaults.");
			return false;
		}
		return true;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::set_ramp_parm(godot::String parm_name, godot::Array stops)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot set ramp parameter - HDA not instantiated or license issue", "Set ramp " + parm_name);
	}

	HAPI_NodeId nid = node_id;
	return submit_failable("Set ramp " + parm_name, nid, [nid, parm_name, stops](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		if (!GodotHAPI::Util::Parm::set_ramp_parm(mgr, nid, parm_name, stops))
		{
			fail(task, "Failed to set ramp parameter '" + parm_name + "'.");
			return false;
		}
		return true;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_input_names()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot get input names - HDA not instantiated or license issue", "Get input names");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get input names", nid, [nid](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::get_input_names(mgr, nid);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::cook()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot cook node - HDA not instantiated or license issue", "Cook");
	}

	HAPI_NodeId nid = node_id;

	// A cook Houdini rejects fails its task rather than completing with -1. The -1 was only
	// visible to a caller that knew to look for it, so a script doing the obvious null check
	// on the result ran its output handlers over the previous cook's geometry.
	return submit_failable("Cook", nid, [nid](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
		if (HoudiniApi::CookNode(mgr->get_session(), nid, mgr->get_cook_options()) != HAPI_RESULT_SUCCESS)
		{
			GodotHAPI::Util::Log::error(GodotHAPI::Util::Log::Category::NODE, "Failed to cook node.");
			fail(task, "Houdini refused to start the cook.");
			return godot::Variant();
		}

		// wait_for_cook is what reports whether the cook actually produced anything. It
		// separates a cook that failed outright from one that finished with errors, which is
		// a warning and still usable output.
		if (!mgr->wait_for_cook(nid))
		{
			fail(task, "The cook finished with fatal errors.");
			return godot::Variant();
		}
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_point_output(godot::PackedStringArray preload_attribs)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot read output - HDA not instantiated or license issue", "Get geo output");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get geo output", nid,
			[nid, preload_attribs](HoudiniSessionManager *mgr) -> godot::Variant
			{
				std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = GodotHAPI::Util::Geo::GeoCache::acquire(mgr, nid, false);
				if (!cache)
				{
					return godot::Variant();
				}

				godot::Ref<HoudiniPointOutput> output;
				output.instantiate();
				output->setup(cache, nid);

				// Loaded here, on the worker thread, so the queries the caller makes
				// afterwards are pure in-memory work on the main thread.
				const HAPI_PartInfo *part = cache->points_part();
				if (part != nullptr)
				{
					for (int i = 0; i < preload_attribs.size(); ++i)
					{
						cache->attribute(*part, HAPI_ATTROWNER_POINT, preload_attribs[i]);
					}
				}

				return output;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::fetch_points(godot::Ref<godot::Resource> fetch_point_config)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot fetch points - HDA not instantiated or license issue", "Fetch points");
	}

	if (!fetch_point_config.is_valid() || !fetch_point_config->is_class("Resource"))
	{
		return make_failed("Invalid fetch_point_config!", "Fetch points", node_id);
	}

	HAPI_NodeId nid = node_id;

	return submit("Fetch points", nid, [nid, fetch_point_config](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::fetch_points(mgr, nid, fetch_point_config, false);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_output_summary()
{
	if (get_id() < 0)
	{
		return make_failed("Cannot read output - HDA not instantiated or license issue", "Get output summary");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get output summary", nid,
			[nid](HoudiniSessionManager *mgr) -> godot::Variant
			{
				std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = GodotHAPI::Util::Geo::GeoCache::acquire(mgr, nid, false);
				if (!cache)
				{
					return godot::Dictionary();
				}

				// The part list is already cached, so this only costs the attribute
				// name lookups, one per part and owner, and those are cached too.
				bool has_mesh = false;
				bool has_points = false;
				for (const HAPI_PartInfo &part : cache->parts())
				{
					if (part.type != HAPI_PARTTYPE_MESH)
					{
						continue;
					}
					if (part.faceCount > 0)
					{
						has_mesh = true;
					}
					if (part.vertexCount == 0)
					{
						has_points = true;
					}
				}

				godot::Dictionary summary;
				summary["has_mesh"] = has_mesh;
				summary["has_points"] = has_points;
				summary["has_curves"] = !cache->parts_of_type(HAPI_PARTTYPE_CURVE).empty();
				summary["has_volumes"] = !cache->parts_of_type(HAPI_PARTTYPE_VOLUME).empty();

				const HAPI_PartInfo *points_part = cache->points_part();
				summary["point_attributes"] = points_part != nullptr ? cache->attribute_names(*points_part, HAPI_ATTROWNER_POINT) : godot::PackedStringArray();

				godot::PackedStringArray prim_attributes;
				for (const HAPI_PartInfo &part : cache->parts())
				{
					if (part.type == HAPI_PARTTYPE_MESH && part.faceCount > 0)
					{
						prim_attributes = cache->attribute_names(part, HAPI_ATTROWNER_PRIM);
						break;
					}
				}
				summary["prim_attributes"] = prim_attributes;

				return summary;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_surface_output(godot::PackedStringArray point_attribs, godot::PackedStringArray preload_attribs)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot read surfaces - HDA not instantiated or license issue", "Get surface output");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get surface output", nid,
			[nid, point_attribs, preload_attribs](HoudiniSessionManager *mgr) -> godot::Variant
			{
				std::shared_ptr<GodotHAPI::Util::Geo::GeoCache> cache = GodotHAPI::Util::Geo::GeoCache::acquire(mgr, nid, false);
				if (!cache)
				{
					return godot::Variant();
				}

				godot::Ref<HoudiniSurfaceOutput> surfaces;
				surfaces.instantiate();
				// Reads the primitive and vertex lists here, on the worker thread, so
				// the queries the caller makes afterwards are pure in-memory work.
				surfaces->setup(cache, nid, point_attribs);
				surfaces->load_attributes_now(preload_attribs);

				return surfaces;
			});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::fetch_surfaces(godot::Ref<godot::Resource> fetch_surface_config)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot fetch surfaces - HDA not instantiated or license issue", "Fetch surfaces");
	}

	if (!fetch_surface_config.is_valid() || !fetch_surface_config->is_class("Resource"))
	{
		return make_failed("Invalid fetch_surface_config!", "Fetch surfaces", node_id);
	}

	HAPI_NodeId nid = node_id;

	return submit("Fetch surfaces", nid, [nid, fetch_surface_config](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::fetch_surfaces(mgr, nid, fetch_surface_config, false);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::get_heightfield_layers(godot::PackedStringArray read_prim_attribs)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot get heightfield layers - HDA not instantiated or license issue", "Get heightfield layers");
	}

	HAPI_NodeId nid = node_id;

	return submit("Get heightfield layers", nid, [nid, read_prim_attribs](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::get_heightfield_layers(mgr, nid, read_prim_attribs, false);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::fetch_heightfield_layer_image(int part_id)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot fetch heightfield layer - HDA not instantiated or license issue", "Fetch heightfield layer image");
	}

	HAPI_NodeId nid = node_id;

	return submit("Fetch heightfield layer image", nid, [nid, part_id](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::fetch_heightfield_layer_image(mgr, nid, part_id, false);
	});
}

godot::Ref<HoudiniTask> HoudiniAssetNode::fetch_curves(godot::PackedStringArray read_prim_attribs, godot::PackedStringArray read_point_attribs)
{
	if (get_id() < 0)
	{
		return make_failed("Cannot fetch curves - HDA not instantiated or license issue", "Fetch curves");
	}

	HAPI_NodeId nid = node_id;

	return submit("Fetch curves", nid, [nid, read_prim_attribs, read_point_attribs](HoudiniSessionManager *mgr) -> godot::Variant {
		return GodotHAPI::Util::Geo::fetch_curves(mgr, nid, read_prim_attribs, read_point_attribs, false);
	});
}

void HoudiniAssetNode::set_op_name(godot::String name) { op_name = name; }

godot::String HoudiniAssetNode::get_op_name() const { return op_name; }

void HoudiniAssetNode::set_hda_file_path(godot::String path) { hda_file_path = path; }

godot::String HoudiniAssetNode::get_hda_file_path() const { return hda_file_path; }

void HoudiniAssetNode::set_sub_asset_index(int index) { sub_asset_index = index; }

int HoudiniAssetNode::get_sub_asset_index() const { return sub_asset_index; }

void HoudiniAssetNode::set_load_from_memory(bool enabled) { load_from_memory = enabled; }

bool HoudiniAssetNode::get_load_from_memory() const { return load_from_memory; }

void HoudiniAssetNode::set_geo_file_path(godot::String path) { geo_file_path = path; }

godot::String HoudiniAssetNode::get_geo_file_path() const { return geo_file_path; }

godot::PackedStringArray HoudiniAssetNode::get_available_asset_names() const { return available_asset_names; }

void HoudiniAssetNode::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("load_and_instantiate_hda", "file_path", "sub_asset_index", "load_from_memory", "allow_overwrite"),
			&HoudiniAssetNode::load_and_instantiate_hda, DEFVAL(0), DEFVAL(false), DEFVAL(true));
	godot::ClassDB::bind_method(godot::D_METHOD("load_geo_file", "file_path"), &HoudiniAssetNode::load_geo_file);
	godot::ClassDB::bind_method(godot::D_METHOD("save_geo_to_file", "file_path"), &HoudiniAssetNode::save_geo_to_file);
	godot::ClassDB::bind_method(godot::D_METHOD("reload_hda", "preserve_preset"), &HoudiniAssetNode::reload_hda, DEFVAL(true));
	godot::ClassDB::bind_method(godot::D_METHOD("destroy_node"), &HoudiniAssetNode::destroy_node);
	godot::ClassDB::bind_method(godot::D_METHOD("set_parm", "parm_name", "value"), &HoudiniAssetNode::set_parm);
	godot::ClassDB::bind_method(godot::D_METHOD("set_parms_batch", "parms"), &HoudiniAssetNode::set_parms_batch);
	godot::ClassDB::bind_method(godot::D_METHOD("revert_parm_to_default", "parm_name", "index"), &HoudiniAssetNode::revert_parm_to_default, DEFVAL(-1));
	godot::ClassDB::bind_method(godot::D_METHOD("revert_all_parms_to_default"), &HoudiniAssetNode::revert_all_parms_to_default);
	godot::ClassDB::bind_method(godot::D_METHOD("set_ramp_parm", "parm_name", "stops"), &HoudiniAssetNode::set_ramp_parm);
	godot::ClassDB::bind_method(godot::D_METHOD("insert_multiparm_instance", "parm_id", "index"), &HoudiniAssetNode::insert_multiparm_instance);
	godot::ClassDB::bind_method(godot::D_METHOD("remove_multiparm_instance", "parm_id", "index"), &HoudiniAssetNode::remove_multiparm_instance);
	godot::ClassDB::bind_method(godot::D_METHOD("get_preset"), &HoudiniAssetNode::get_preset);
	godot::ClassDB::bind_method(godot::D_METHOD("set_preset", "preset"), &HoudiniAssetNode::set_preset);
	godot::ClassDB::bind_method(godot::D_METHOD("get_input_names"), &HoudiniAssetNode::get_input_names);
	godot::ClassDB::bind_method(godot::D_METHOD("get_parms_dict"), &HoudiniAssetNode::get_parms_dict);
	godot::ClassDB::bind_method(godot::D_METHOD("set_op_name", "name"), &HoudiniAssetNode::set_op_name);
	godot::ClassDB::bind_method(godot::D_METHOD("get_op_name"), &HoudiniAssetNode::get_op_name);
	godot::ClassDB::bind_method(godot::D_METHOD("set_hda_file_path", "path"), &HoudiniAssetNode::set_hda_file_path);
	godot::ClassDB::bind_method(godot::D_METHOD("get_hda_file_path"), &HoudiniAssetNode::get_hda_file_path);
	godot::ClassDB::bind_method(godot::D_METHOD("set_sub_asset_index", "index"), &HoudiniAssetNode::set_sub_asset_index);
	godot::ClassDB::bind_method(godot::D_METHOD("get_sub_asset_index"), &HoudiniAssetNode::get_sub_asset_index);
	godot::ClassDB::bind_method(godot::D_METHOD("set_load_from_memory", "enabled"), &HoudiniAssetNode::set_load_from_memory);
	godot::ClassDB::bind_method(godot::D_METHOD("get_load_from_memory"), &HoudiniAssetNode::get_load_from_memory);
	godot::ClassDB::bind_method(godot::D_METHOD("set_geo_file_path", "path"), &HoudiniAssetNode::set_geo_file_path);
	godot::ClassDB::bind_method(godot::D_METHOD("get_geo_file_path"), &HoudiniAssetNode::get_geo_file_path);
	godot::ClassDB::bind_method(godot::D_METHOD("get_available_asset_names"), &HoudiniAssetNode::get_available_asset_names);
	godot::ClassDB::bind_method(godot::D_METHOD("cook"), &HoudiniAssetNode::cook);
	godot::ClassDB::bind_method(godot::D_METHOD("get_point_output", "preload_attribs"), &HoudiniAssetNode::get_point_output, DEFVAL(godot::PackedStringArray()));
	godot::ClassDB::bind_method(godot::D_METHOD("fetch_points", "fetch_point_config"), &HoudiniAssetNode::fetch_points);
	godot::ClassDB::bind_method(godot::D_METHOD("get_output_summary"), &HoudiniAssetNode::get_output_summary);
	godot::ClassDB::bind_method(godot::D_METHOD("get_surface_output", "point_attribs", "preload_attribs"), &HoudiniAssetNode::get_surface_output,
			DEFVAL(godot::PackedStringArray()), DEFVAL(godot::PackedStringArray()));
	godot::ClassDB::bind_method(godot::D_METHOD("fetch_surfaces", "fetch_surface_config"), &HoudiniAssetNode::fetch_surfaces);
	godot::ClassDB::bind_method(
			godot::D_METHOD("get_heightfield_layers", "read_prim_attribs"), &HoudiniAssetNode::get_heightfield_layers, DEFVAL(godot::PackedStringArray()));
	godot::ClassDB::bind_method(godot::D_METHOD("fetch_heightfield_layer_image", "part_id"), &HoudiniAssetNode::fetch_heightfield_layer_image);
	godot::ClassDB::bind_method(godot::D_METHOD("fetch_curves", "read_prim_attribs", "read_point_attribs"), &HoudiniAssetNode::fetch_curves,
			DEFVAL(godot::PackedStringArray()), DEFVAL(godot::PackedStringArray()));
	ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "op_name"), "set_op_name", "get_op_name");
	ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "hda_file_path"), "set_hda_file_path", "get_hda_file_path");
	ADD_PROPERTY(godot::PropertyInfo(godot::Variant::INT, "sub_asset_index"), "set_sub_asset_index", "get_sub_asset_index");
	ADD_PROPERTY(godot::PropertyInfo(godot::Variant::BOOL, "load_from_memory"), "set_load_from_memory", "get_load_from_memory");
	ADD_PROPERTY(godot::PropertyInfo(godot::Variant::STRING, "geo_file_path"), "set_geo_file_path", "get_geo_file_path");

	godot::ClassDB::bind_integer_constant(get_class_static(), "", "CURVE_TYPE_BEZIER", GodotHAPI::Util::CURVE_TYPE_BEZIER);
	godot::ClassDB::bind_integer_constant(get_class_static(), "", "CURVE_TYPE_NURBS", GodotHAPI::Util::CURVE_TYPE_NURBS);
	godot::ClassDB::bind_integer_constant(get_class_static(), "", "CURVE_TYPE_LINEAR", GodotHAPI::Util::CURVE_TYPE_LINEAR);
}

} // namespace GodotHAPI
