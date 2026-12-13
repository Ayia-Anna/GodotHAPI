#include "houdini_engine.h"
#include "houdini_nodes/houdini_curve_input_node.h"
#include "util/geo/input.h"
#include "util/geo/transform.h"
#include "util/hash/fnv.h"
#include "util/log/log.h"
#include "util/node/create_nodes.h"
#include "util/task/task_helpers.h"

using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::make_noop;
using GodotHAPI::Util::Task::submit;

namespace GodotHAPI
{

HoudiniCurveInputNode::HoudiniCurveInputNode() {}

HoudiniCurveInputNode::~HoudiniCurveInputNode() {}

void HoudiniCurveInputNode::reset_node_id()
{
	HoudiniBaseInputNode::reset_node_id();
	last_curve_hash = 0;
}

godot::Ref<HoudiniTask> HoudiniCurveInputNode::instantiate()
{
	HAPI_NodeId nid = node_id;
	godot::String name = node_name;
	// A reference, not a raw pointer: the task runs on the worker thread and must not
	// find this node destroyed underneath it if the owning script is freed meanwhile.
	godot::Ref<HoudiniCurveInputNode> self = this;

	return submit("Instantiate curve input", nid, [self, name, nid](HoudiniSessionManager *mgr) -> godot::Variant {
		self->node_id = GodotHAPI::Util::Node::create_and_cook_input_curve_node(mgr, name, nid);
		mgr->register_node(self.ptr());
		return self->node_id;
	});
}

godot::Ref<HoudiniTask> HoudiniCurveInputNode::set_curve_from_path_3d(godot::Path3D *path3d, float target_length, bool force)
{
	if (path3d == nullptr)
	{
		return make_failed("Path3D is null", "Set curve from Path3D");
	}

	// Extract curve data and transform on main thread
	godot::Ref<godot::Curve3D> curve = path3d->get_curve();
	godot::Transform3D xform = path3d->get_global_transform();
	HAPI_NodeId nid = node_id;

	if (curve.is_null() || !curve.is_valid())
	{
		return make_failed("Curve3D is null or invalid", "Set curve from Path3D");
	}

	// Tessellate on main thread so we can hash and avoid double-tessellation
	godot::PackedVector3Array tessellated = curve->tessellate_even_length(10, target_length);

	using namespace GodotHAPI::Util::Hash;
	uint64_t hash = FNV_OFFSET;
	hash = hash_packed_vector3(tessellated, hash);
	hash = hash_float(target_length, hash);
	hash = hash_transform(xform, hash);

	if (!force && hash == last_curve_hash)
	{
		return make_noop("Set curve from Path3D (cached)", nid);
	}

	last_curve_hash = hash;

	return submit("Set curve from Path3D", nid, [nid, tessellated, xform](HoudiniSessionManager *mgr) -> godot::Variant {
		GodotHAPI::Util::Geo::create_input_from_curve3d(mgr, tessellated, nid);
		mgr->wait_for_ready();
		GodotHAPI::Util::Geo::set_object_transform(mgr, nid, xform);
		return 0;
	});
}

godot::Ref<HoudiniTask> HoudiniCurveInputNode::set_bezier_curve_from_path_3d(godot::Path3D *path3d, bool force)
{
	if (path3d == nullptr)
	{
		return make_failed("Path3D is null", "Set Bezier curve from Path3D");
	}

	godot::Ref<godot::Curve3D> curve = path3d->get_curve();
	if (curve.is_null() || !curve.is_valid() || curve->get_point_count() < 2)
	{
		return make_failed("Curve3D must contain at least 2 points", "Set Bezier curve from Path3D");
	}

	const godot::Transform3D xform = path3d->is_inside_tree() ? path3d->get_global_transform() : path3d->get_transform();
	const int pt_count = curve->get_point_count();
	const bool closed = curve->is_closed();

	// Build cubic Bezier CV sequence on main thread: P0, P0+out0, P1+in1, P1, ...
	godot::PackedVector3Array cvs;
	godot::PackedFloat32Array tilts;
	const int seg_count = closed ? pt_count : (pt_count - 1);
	for (int i = 0; i < seg_count; ++i)
	{
		const int next_i = (i + 1) % pt_count;
		const godot::Vector3 p0 = curve->get_point_position(i);
		const godot::Vector3 out0 = p0 + curve->get_point_out(i);
		const godot::Vector3 p1 = curve->get_point_position(next_i);
		const godot::Vector3 in1 = p1 + curve->get_point_in(next_i);
		const float t0 = curve->get_point_tilt(i);
		const float t1 = curve->get_point_tilt(next_i);

		if (i == 0)
		{
			cvs.append(p0);
			tilts.append(t0);
		}
		cvs.append(out0);
		tilts.append(t0);
		cvs.append(in1);
		tilts.append(t1);
		cvs.append(p1);
		tilts.append(t1);
	}

	using namespace GodotHAPI::Util::Hash;
	uint64_t hash = FNV_OFFSET;
	hash = hash_packed_vector3(cvs, hash);
	hash = hash_combine(hash, static_cast<uint64_t>(closed ? 1 : 0));
	hash = hash_transform(xform, hash);

	HAPI_NodeId nid = node_id;
	if (!force && hash == last_curve_hash)
	{
		return make_noop("Set Bezier curve from Path3D (cached)", nid);
	}
	last_curve_hash = hash;

	godot::Ref<HoudiniCurveInputNode> self = this;
	return submit("Set Bezier curve from Path3D", nid, [self, nid, cvs, tilts, closed, xform](HoudiniSessionManager *mgr) -> godot::Variant {
		HAPI_NodeId out_id = GodotHAPI::Util::Geo::create_input_from_bezier_curve(mgr, cvs, tilts, closed, nid);
		self->node_id = out_id;
		mgr->register_node(self.ptr());
		mgr->wait_for_ready();
		GodotHAPI::Util::Geo::set_object_transform(mgr, out_id, xform);
		return out_id;
	});
}

void HoudiniCurveInputNode::_bind_methods()
{
	godot::ClassDB::bind_method(
			godot::D_METHOD("set_curve_from_path_3d", "path_3d", "target_length", "force"), &HoudiniCurveInputNode::set_curve_from_path_3d, DEFVAL(false));
	godot::ClassDB::bind_method(
			godot::D_METHOD("set_bezier_curve_from_path_3d", "path_3d", "force"), &HoudiniCurveInputNode::set_bezier_curve_from_path_3d, DEFVAL(false));
}

} // namespace GodotHAPI
