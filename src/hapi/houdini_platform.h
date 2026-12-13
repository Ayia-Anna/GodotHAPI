#ifndef GODOT_HAPI_PLATFORM_H
#define GODOT_HAPI_PLATFORM_H

class HoudiniPlatform
{
public:
	static void set_env_vars();
	static void *initialize_hapi();
	static bool free_lib_hapil(void *libHAPIL);
	static void *get_dll_export(void *library_handle, const char *export_name);
	static void *load_lib_hapil();

	// Houdini install to use: the godot_hapi/houdini_installation_path project setting,
	// then $HFS, then get_default_houdini_path().
	static const char *get_houdini_path();

	// Stock install location of the Houdini version GodotHAPI is built against, for the
	// platform this build runs on.
	static const char *get_default_houdini_path();
};

#endif // GODOT_HAPI_PLATFORM_H