#include "register_types.h"

#include "hego_api.h"
#include "hego_task.h"
#include "util/cop/cop_output.h"
#include "util/geo/fetch_instancers.h"
#include "util/geo/geo_output.h"
#include "util/handle/handle_query.h"
#include "util/log/log.h"
#include "util/material/material_extractor.h"
#include "util/session/session_sync.h"
#include "util/session/viewport_sync.h"

#include "hego_nodes/hego_base_node.h"

#include "hego_nodes/hego_asset_node.h"
#include "hego_nodes/hego_curve_input_node.h"
#include "hego_nodes/hego_heightfield_input_node.h"
#include "hego_nodes/hego_input_node.h"
#include "hego_nodes/hego_merge_node.h"
#include "hego_nodes/hego_trackable_node.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

void initialize_hego_module(ModuleInitializationLevel p_level)
{
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
	{
		return;
	}

	ClassDB::register_class<HEGo::HEGoTask>();

	// The log comes first: everything below it, HEGoAPI's constructor included,
	// logs while starting up.
	ClassDB::register_class<HEGo::Util::Log::HEGoLog>();
	memnew(HEGo::Util::Log::HEGoLog);
	HEGo::Util::Log::HEGoLog::get_singleton()->configure();

	ClassDB::register_class<HEGo::HEGoPointOutput>();
	ClassDB::register_class<HEGo::HEGoPointSelection>();
	ClassDB::register_class<HEGo::HEGoSurfaceOutput>();
	ClassDB::register_class<HEGo::HEGoSurfaceSelection>();
	ClassDB::register_class<HEGo::HEGoSessionSync>();
	ClassDB::register_class<HEGo::HEGoViewportSync>();
	ClassDB::register_class<HEGo::HEGoMaterialExtractor>();
	ClassDB::register_class<HEGo::HEGoCopOutput>();
	ClassDB::register_class<HEGo::HEGoInstancerExtractor>();
	ClassDB::register_class<HEGo::HEGoHandleQuery>();

	ClassDB::register_class<HEGo::HEGoAPI>();
	memnew(HEGo::HEGoAPI);

	GDREGISTER_ABSTRACT_CLASS(HEGo::HEGoTrackableNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoBaseNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoInputReceiverNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoTransformableNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoTransformableNamedNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoBaseInputNode);
	GDREGISTER_VIRTUAL_CLASS(HEGo::HEGoTransformableInputReceiverNode);

	// ClassDB::register_abstract_class<HEGo::HEGoBaseNode>();
	// ClassDB::register_class<HEGo::HEGoInputReceiverNode>(true);
	// ClassDB::register_class<HEGo::HEGoTransformableNode>(true);
	ClassDB::register_class<HEGo::HEGoAssetNode>();

	ClassDB::register_class<HEGo::HEGoMergeNode>();
	ClassDB::register_class<HEGo::HEGoInputNode>();
	ClassDB::register_class<HEGo::HEGoCurveInputNode>();
	ClassDB::register_class<HEGo::HEGoHeightfieldInputNode>();
}

void uninitialize_hego_module(ModuleInitializationLevel p_level)
{
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE)
	{
		return;
	}

	// Tear down HEGoAPI before HEGoLog so its destructor can still log if a session
	// was left open, and so neither the singleton nor completed task refs leak in ObjectDB.
	if (HEGo::HEGoAPI *api = HEGo::HEGoAPI::get_singleton())
	{
		memdelete(api);
	}

	if (HEGo::Util::Log::HEGoLog *log = HEGo::Util::Log::HEGoLog::get_singleton())
	{
		memdelete(log);
	}
}

extern "C"
{
	// Initialization.
	GDExtensionBool GDE_EXPORT hego_library_init(
			GDExtensionInterfaceGetProcAddress p_get_proc_address, const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization)
	{
		godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

		init_obj.register_initializer(initialize_hego_module);
		init_obj.register_terminator(uninitialize_hego_module);
		init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);

		return init_obj.init();
	}
}