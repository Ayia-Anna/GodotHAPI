@tool
class_name HoudiniCopTextureOutput
extends RefCounted

## High-level GDScript helper (P1.6) wrapping [HoudiniCopOutput] to fetch Houdini 22.0
## Copernicus (COPs) images as Godot [Image] / [ImageTexture] and optionally save them.

static var _extractor: HoudiniCopOutput = HoudiniCopOutput.new()


## Fetches a COP / Copernicus node output as an [Image] (PNG 8-bit or RAW_FLOAT32 32-bit float).
static func fetch_image(
	host: Node,
	cop_node_id: int,
	output_name: String = "",
	image_planes: String = "C A",
	file_format: String = "PNG",
) -> Image:
	var result = await HoudiniNodeUtil.await_task(
		host,
		_extractor.extract_cop_image(cop_node_id, output_name, image_planes, file_format)
	)
	return result if result is Image else null


## Fetches a COP / Copernicus node output directly as a Godot [ImageTexture].
static func fetch_texture(
	host: Node,
	cop_node_id: int,
	output_name: String = "",
	image_planes: String = "C A",
	file_format: String = "PNG",
) -> ImageTexture:
	var img := await fetch_image(host, cop_node_id, output_name, image_planes, file_format)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


## Uploads a Godot [Texture2D] (or [Image]) into Houdini Copernicus and returns the created COP node ID.
static func upload_texture_to_cop(host: Node, parent_node_id: int, texture_or_image: Resource, flip_y: bool = true) -> int:
	var img: Image = null
	if texture_or_image is Image:
		img = texture_or_image
	elif texture_or_image is Texture2D:
		img = texture_or_image.get_image()
	if img == null or img.is_empty():
		return -1
	var result = await HoudiniNodeUtil.await_task(host, _extractor.create_cop_image(parent_node_id, img, flip_y))
	return int(result) if result != null else -1
