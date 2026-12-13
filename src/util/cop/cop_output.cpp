#include "util/cop/cop_output.h"

#include "hapi/houdini_api.h"
#include "houdini_engine.h"
#include "houdini_session_manager.h"
#include "util/houdini_util.h"
#include "util/log/log.h"
#include "util/task/task_helpers.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include <cstring>
#include <vector>

using GodotHAPI::Util::Task::fail;
using GodotHAPI::Util::Task::make_failed;
using GodotHAPI::Util::Task::submit_failable;

namespace GodotHAPI
{
namespace
{
bool cop_session_ready()
{
	HoudiniEngine *api = HoudiniEngine::get_singleton();
	return api != nullptr && api->get_session_manager() != nullptr && api->get_session_manager()->is_session_active();
}
} // namespace

godot::Ref<HoudiniTask> HoudiniCopOutput::extract_cop_image(
		int cop_node_id, godot::String output_name, godot::String image_planes, godot::String file_format)
{
	if (!cop_session_ready() || cop_node_id < 0)
	{
		return make_failed("Cannot extract COP image - invalid node or inactive session.", "Extract COP image", cop_node_id);
	}

	return submit_failable("Extract COP image", cop_node_id,
			[cop_node_id, output_name, image_planes, file_format](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				HAPI_Session *session = mgr->get_session();
				HAPI_Result render_res = HAPI_RESULT_FAILURE;
				if (!output_name.is_empty())
				{
					const godot::CharString out_cs = output_name.utf8();
					render_res = HoudiniApi::RenderCOPOutputToImage(session, cop_node_id, out_cs.get_data());
				}
				else
				{
					render_res = HoudiniApi::RenderCOPToImage(session, cop_node_id);
				}

				if (render_res != HAPI_RESULT_SUCCESS)
				{
					fail(task, "RenderCOPToImage failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
					return godot::Ref<godot::Image>();
				}

				const godot::String fmt_upper = file_format.to_upper();
				const godot::CharString planes_cs = image_planes.is_empty() ? godot::String("C A").utf8() : image_planes.utf8();

				if (fmt_upper == "RAW_FLOAT32")
				{
					HAPI_ImageInfo info = HoudiniApi::ImageInfo_Create();
					if (HoudiniApi::GetImageInfo(session, cop_node_id, &info) != HAPI_RESULT_SUCCESS || info.xRes <= 0 || info.yRes <= 0)
					{
						fail(task, "GetImageInfo failed for COP node.");
						return godot::Ref<godot::Image>();
					}
					info.dataFormat = HAPI_IMAGE_DATA_FLOAT32;
					info.interleaved = true;
					info.packing = HAPI_IMAGE_PACKING_RGBA;
					HoudiniApi::SetImageInfo(session, cop_node_id, &info);

					int buf_size = 0;
					if (HoudiniApi::ExtractImageToMemory(session, cop_node_id, "RAW", planes_cs.get_data(), &buf_size) != HAPI_RESULT_SUCCESS ||
							buf_size <= 0)
					{
						if (HoudiniApi::ExtractImageToMemory(session, cop_node_id, "RAW", "C", &buf_size) != HAPI_RESULT_SUCCESS || buf_size <= 0)
						{
							fail(task, "ExtractImageToMemory(RAW) failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
							return godot::Ref<godot::Image>();
						}
					}

					godot::PackedByteArray raw_bytes;
					raw_bytes.resize(buf_size);
					if (HoudiniApi::GetImageMemoryBuffer(
								session, cop_node_id, reinterpret_cast<char *>(raw_bytes.ptrw()), buf_size) != HAPI_RESULT_SUCCESS)
					{
						fail(task, "GetImageMemoryBuffer(RAW) failed.");
						return godot::Ref<godot::Image>();
					}

					const int expected_rgba = info.xRes * info.yRes * 4 * static_cast<int>(sizeof(float));
					const int expected_rgb = info.xRes * info.yRes * 3 * static_cast<int>(sizeof(float));
					if (buf_size == expected_rgba)
					{
						return godot::Image::create_from_data(info.xRes, info.yRes, false, godot::Image::FORMAT_RGBAF, raw_bytes);
					}
					if (buf_size == expected_rgb)
					{
						return godot::Image::create_from_data(info.xRes, info.yRes, false, godot::Image::FORMAT_RGBF, raw_bytes);
					}
					fail(task, "Unexpected RAW float buffer size from COP node.");
					return godot::Ref<godot::Image>();
				}

				const godot::CharString fmt_cs = fmt_upper.is_empty() ? godot::String("PNG").utf8() : fmt_upper.utf8();
				int buf_size = 0;
				if (HoudiniApi::ExtractImageToMemory(session, cop_node_id, fmt_cs.get_data(), planes_cs.get_data(), &buf_size) != HAPI_RESULT_SUCCESS ||
						buf_size <= 0)
				{
					if (HoudiniApi::ExtractImageToMemory(session, cop_node_id, fmt_cs.get_data(), "C", &buf_size) != HAPI_RESULT_SUCCESS ||
							buf_size <= 0)
					{
						fail(task, "ExtractImageToMemory failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
						return godot::Ref<godot::Image>();
					}
				}

				godot::PackedByteArray bytes;
				bytes.resize(buf_size);
				if (HoudiniApi::GetImageMemoryBuffer(session, cop_node_id, reinterpret_cast<char *>(bytes.ptrw()), buf_size) != HAPI_RESULT_SUCCESS)
				{
					fail(task, "GetImageMemoryBuffer failed.");
					return godot::Ref<godot::Image>();
				}

				godot::Ref<godot::Image> img;
				img.instantiate();
				godot::Error err = godot::ERR_UNAVAILABLE;
				if (fmt_upper == "BMP")
				{
					err = img->load_bmp_from_buffer(bytes);
				}
				else if (fmt_upper == "TGA")
				{
					err = img->load_tga_from_buffer(bytes);
				}
				else
				{
					err = img->load_png_from_buffer(bytes);
				}
				if (err != godot::OK)
				{
					fail(task, "Failed to decode extracted COP image buffer.");
					return godot::Ref<godot::Image>();
				}
				return img;
			});
}

godot::Ref<HoudiniTask> HoudiniCopOutput::create_cop_image(int parent_node_id, godot::Ref<godot::Image> image, bool flip_y)
{
	if (!cop_session_ready())
	{
		return make_failed("Cannot upload COP image - Houdini session is not active.", "Create COP image", parent_node_id);
	}
	if (image.is_null() || image->is_empty())
	{
		return make_failed("Cannot upload COP image - Godot Image is null or empty.", "Create COP image", parent_node_id);
	}

	// Snapshot pixel bytes on main thread into tightly packed RGBA float32.
	godot::Ref<godot::Image> rgba = image->duplicate();
	if (rgba->is_compressed())
	{
		rgba->decompress();
	}
	if (rgba->get_format() != godot::Image::FORMAT_RGBAF)
	{
		rgba->convert(godot::Image::FORMAT_RGBAF);
	}
	const int width = rgba->get_width();
	const int height = rgba->get_height();
	const godot::PackedByteArray data = rgba->get_data();
	const int float_count = static_cast<int>(data.size() / sizeof(float));
	std::vector<float> floats(static_cast<size_t>(float_count));
	if (float_count > 0)
	{
		std::memcpy(floats.data(), data.ptr(), static_cast<size_t>(float_count) * sizeof(float));
	}

	return submit_failable("Create COP image", parent_node_id,
			[parent_node_id, width, height, flip_y, floats = std::move(floats)](HoudiniSessionManager *mgr, HoudiniTask *task) -> godot::Variant {
				HAPI_Session *session = mgr->get_session();
				HAPI_NodeId new_node_id = -1;
				const HAPI_Result res = HoudiniApi::CreateCOPImage(session, parent_node_id, width, height, HAPI_IMAGE_PACKING_RGBA, false, flip_y,
						floats.data(), 0, static_cast<int>(floats.size()), &new_node_id);
				if (res != HAPI_RESULT_SUCCESS || new_node_id < 0)
				{
					fail(task, "CreateCOPImage failed: " + godot::String(GodotHAPI::Util::Hapi::get_last_error(session).c_str()));
					return -1;
				}
				mgr->wait_for_ready();
				return static_cast<int>(new_node_id);
			});
}

void HoudiniCopOutput::_bind_methods()
{
	godot::ClassDB::bind_method(godot::D_METHOD("extract_cop_image", "cop_node_id", "output_name", "image_planes", "file_format"),
			&HoudiniCopOutput::extract_cop_image, DEFVAL(""), DEFVAL("C A"), DEFVAL("PNG"));
	godot::ClassDB::bind_method(
			godot::D_METHOD("create_cop_image", "parent_node_id", "image", "flip_y"), &HoudiniCopOutput::create_cop_image, DEFVAL(true));
}

} // namespace GodotHAPI
