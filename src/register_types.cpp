#include "register_types.h"

#include "houdini_engine.h"
#include "houdini_task.h"
#include "util/cop/cop_output.h"
#include "util/geo/fetch_instancers.h"
#include "util/geo/geo_output.h"
#include "util/handle/handle_query.h"
#include "util/log/log.h"
#include "util/material/material_extractor.h"
#include "util/session/session_sync.h"
#include "util/session/viewport_sync.h"

#include "houdini_nodes/houdini_base_node.h"

#include "houdini_nodes/houdini_asset_node.h"
#include "houdini_nodes/houdini_curve_input_node.h"
#include "houdini_nodes/houdini_heightfield_input_node.h"
#include "houdini_nodes/houdini_input_node.h"
#include "houdini_nodes/houdini_merge_node.h"
#include "houdini_nodes/houdini_trackable_node.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

void initialize_godot_hapi_module(ModuleInitializationLevel p_level)
{
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
	{
		return;
	}

	ClassDB::register_class<GodotHAPI::HoudiniTask>();

	// The log comes first: everything below it, HoudiniEngine's constructor included,
	// logs while starting up.
	ClassDB::register_class<GodotHAPI::Util::Log::HoudiniLog>();
	memnew(GodotHAPI::Util::Log::HoudiniLog);
	GodotHAPI::Util::Log::HoudiniLog::get_singleton()->configure();

	ClassDB::register_class<GodotHAPI::HoudiniPointOutput>();
	ClassDB::register_class<GodotHAPI::HoudiniPointSelection>();
	ClassDB::register_class<GodotHAPI::HoudiniSurfaceOutput>();
	ClassDB::register_class<GodotHAPI::HoudiniSurfaceSelection>();
	ClassDB::register_class<GodotHAPI::HoudiniSessionSync>();
	ClassDB::register_class<GodotHAPI::HoudiniViewportSync>();
	ClassDB::register_class<GodotHAPI::HoudiniMaterialExtractor>();
	ClassDB::register_class<GodotHAPI::HoudiniCopOutput>();
	ClassDB::register_class<GodotHAPI::HoudiniInstancerExtractor>();
	ClassDB::register_class<GodotHAPI::HoudiniHandleQuery>();

	ClassDB::register_class<GodotHAPI::HoudiniEngine>();
	memnew(GodotHAPI::HoudiniEngine);

	GDREGISTER_ABSTRACT_CLASS(GodotHAPI::HoudiniTrackableNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniBaseNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniInputReceiverNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniTransformableNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniTransformableNamedNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniBaseInputNode);
	GDREGISTER_VIRTUAL_CLASS(GodotHAPI::HoudiniTransformableInputReceiverNode);

	// ClassDB::register_abstract_class<GodotHAPI::HoudiniBaseNode>();
	// ClassDB::register_class<GodotHAPI::HoudiniInputReceiverNode>(true);
	// ClassDB::register_class<GodotHAPI::HoudiniTransformableNode>(true);
	ClassDB::register_class<GodotHAPI::HoudiniAssetNode>();

	ClassDB::register_class<GodotHAPI::HoudiniMergeNode>();
	ClassDB::register_class<GodotHAPI::HoudiniInputNode>();
	ClassDB::register_class<GodotHAPI::HoudiniCurveInputNode>();
	ClassDB::register_class<GodotHAPI::HoudiniHeightfieldInputNode>();
}

void uninitialize_godot_hapi_module(ModuleInitializationLevel p_level)
{
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
	{
		return;
	}

	// Tear down HoudiniEngine before HoudiniLog so its destructor can still log if a session
	// was left open, and so neither the singleton nor completed task refs leak in ObjectDB.
	if (GodotHAPI::HoudiniEngine *api = GodotHAPI::HoudiniEngine::get_singleton())
	{
		memdelete(api);
	}

	if (GodotHAPI::Util::Log::HoudiniLog *log = GodotHAPI::Util::Log::HoudiniLog::get_singleton())
	{
		memdelete(log);
	}
}

extern "C"
{
	// Initialization.
	GDExtensionBool GDE_EXPORT godot_hapi_library_init(
			GDExtensionInterfaceGetProcAddress p_get_proc_address, const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization)
	{
		godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

		init_obj.register_initializer(initialize_godot_hapi_module);
		init_obj.register_terminator(uninitialize_godot_hapi_module);
		init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);

		return init_obj.init();
	}
}