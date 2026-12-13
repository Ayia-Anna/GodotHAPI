#ifndef GODOT_HAPI_COP_OUTPUT_H
#define GODOT_HAPI_COP_OUTPUT_H

#include "houdini_task.h"

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

namespace GodotHAPI
{

// Dedicated C++ subdomain (P1.6 / P1.7) for Houdini 22.0 Copernicus (COPs) texture
// extraction (8-bit PNG & 16/32-bit raw float images) and Texture2D -> COP image upload.
class HoudiniCopOutput : public godot::RefCounted
{
	GDCLASS(HoudiniCopOutput, godot::RefCounted)

public:
	HoudiniCopOutput() = default;
	~HoudiniCopOutput() override = default;

	// Extracts a COP / Copernicus node output into a Godot Image.
	// file_format: "PNG" (default, 8-bit) or "RAW_FLOAT32" (32-bit float RGBA via HAPI raw buffer).
	godot::Ref<HoudiniTask> extract_cop_image(
			int cop_node_id, godot::String output_name = "", godot::String image_planes = "C A", godot::String file_format = "PNG");

	// Uploads a Godot Image into Houdini Copernicus via HAPI_CreateCOPImage.
	// Returns the newly created COP node ID (or -1 on failure).
	godot::Ref<HoudiniTask> create_cop_image(int parent_node_id, godot::Ref<godot::Image> image, bool flip_y = true);

	static void _bind_methods();
};

} // namespace GodotHAPI

#endif // GODOT_HAPI_COP_OUTPUT_H
