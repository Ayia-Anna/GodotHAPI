#include "houdini_util.h"

#include <algorithm>
#include <cstring>
#include <string>
#include <unordered_map>
#include <vector>

namespace GodotHAPI
{
namespace Util
{
namespace Hapi
{
namespace
{
// HAPI reports buffer lengths that include the terminating null, and writes the
// string into a buffer of exactly that size. Reading into a std::string of that
// length keeps the allocation and the free in one place, and the extra element
// guarantees a terminator even if HAPI writes nothing at all.
//
// reader() is whatever HAPI call fills the buffer; it gets the buffer and its length.
template <typename Reader> std::string read_hapi_string(int buffer_length, Reader reader)
{
	if (buffer_length <= 0)
		return std::string();

	std::vector<char> buffer(static_cast<size_t>(buffer_length) + 1, '\0');
	if (reader(buffer.data(), buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string();

	// Trust the terminator rather than buffer_length: HAPI counts the null byte.
	return std::string(buffer.data());
}
} // namespace

std::string get_last_error(HAPI_Session *session)
{
	int buffer_length = 0;
	if (HoudiniApi::GetStatusStringBufLength(session, HAPI_STATUS_CALL_RESULT, HAPI_STATUSVERBOSITY_ERRORS, &buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string();

	return read_hapi_string(buffer_length, [&](char *buffer, int length) { return HoudiniApi::GetStatusString(session, HAPI_STATUS_CALL_RESULT, buffer, length); });
}

std::string get_last_cook_error(HAPI_Session *session)
{
	int buffer_length = 0;
	if (HoudiniApi::GetStatusStringBufLength(session, HAPI_STATUS_COOK_RESULT, HAPI_STATUSVERBOSITY_ALL, &buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string("buffer error");

	return read_hapi_string(buffer_length, [&](char *buffer, int length) { return HoudiniApi::GetStatusString(session, HAPI_STATUS_COOK_RESULT, buffer, length); });
}

std::string get_last_cook_status(HAPI_Session *session)
{
	int buffer_length = 0;
	if (HoudiniApi::GetStatusStringBufLength(session, HAPI_STATUS_COOK_STATE, HAPI_STATUSVERBOSITY_ERRORS, &buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string("buffer error");

	return read_hapi_string(buffer_length, [&](char *buffer, int length) { return HoudiniApi::GetStatusString(session, HAPI_STATUS_COOK_STATE, buffer, length); });
}

std::string get_connection_error()
{
	int buffer_length = 0;
	if (HoudiniApi::GetConnectionErrorLength(&buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string();

	return read_hapi_string(buffer_length, [](char *buffer, int length) { return HoudiniApi::GetConnectionError(buffer, length, true); });
}

std::string get_string(const HAPI_Session *session, HAPI_StringHandle string_handle)
{
	int buffer_length = 0;
	if (HoudiniApi::GetStringBufLength(session, string_handle, &buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string();

	return read_hapi_string(buffer_length, [&](char *buffer, int length) { return HoudiniApi::GetString(session, string_handle, buffer, length); });
}

godot::String get_godot_string(const HAPI_Session *session, HAPI_StringHandle string_handle)
{
	return godot::String::utf8(get_string(session, string_handle).c_str());
}

std::vector<godot::String> get_strings_batch(const HAPI_Session *session, const HAPI_StringHandle *handles, int count)
{
	std::vector<godot::String> result;
	if (session == nullptr || handles == nullptr || count <= 0)
	{
		return result;
	}

	result.resize(static_cast<size_t>(count));

	// Deduplicate positive handles before crossing IPC so repeated strings (e.g.
	// material paths across 100k primitives, or shared parm labels) only cross once.
	std::vector<HAPI_StringHandle> unique_handles;
	unique_handles.reserve(static_cast<size_t>(std::min(count, 256)));
	std::unordered_map<HAPI_StringHandle, size_t> handle_to_unique_idx;
	handle_to_unique_idx.reserve(static_cast<size_t>(std::min(count, 256)));

	for (int i = 0; i < count; ++i)
	{
		const HAPI_StringHandle h = handles[i];
		if (h <= 0)
		{
			continue;
		}
		if (handle_to_unique_idx.find(h) == handle_to_unique_idx.end())
		{
			handle_to_unique_idx.emplace(h, unique_handles.size());
			unique_handles.push_back(h);
		}
	}

	if (unique_handles.empty())
	{
		return result;
	}

	int buffer_size = 0;
	if (HoudiniApi::GetStringBatchSize(session, unique_handles.data(), static_cast<int>(unique_handles.size()), &buffer_size) != HAPI_RESULT_SUCCESS ||
			buffer_size <= 0)
	{
		return result;
	}

	std::vector<char> buffer(static_cast<size_t>(buffer_size) + 1, '\0');
	if (HoudiniApi::GetStringBatch(session, buffer.data(), buffer_size) != HAPI_RESULT_SUCCESS)
	{
		return result;
	}

	std::vector<godot::String> unique_strings(unique_handles.size());
	const char *cursor = buffer.data();
	const char *end = buffer.data() + buffer_size;
	for (size_t u = 0; u < unique_handles.size() && cursor < end; ++u)
	{
		const size_t len = std::strlen(cursor);
		unique_strings[u] = godot::String::utf8(cursor, static_cast<int64_t>(len));
		cursor += len + 1;
	}

	for (int i = 0; i < count; ++i)
	{
		const HAPI_StringHandle h = handles[i];
		if (h <= 0)
		{
			continue;
		}
		auto it = handle_to_unique_idx.find(h);
		if (it != handle_to_unique_idx.end())
		{
			result[static_cast<size_t>(i)] = unique_strings[it->second];
		}
	}

	return result;
}

godot::PackedStringArray get_strings_batch_packed(const HAPI_Session *session, const HAPI_StringHandle *handles, int count)
{
	const std::vector<godot::String> strings = get_strings_batch(session, handles, count);
	godot::PackedStringArray packed;
	packed.resize(static_cast<int64_t>(strings.size()));
	godot::String *dst = packed.ptrw();
	for (size_t i = 0; i < strings.size(); ++i)
	{
		dst[i] = strings[i];
	}
	return packed;
}

std::string get_composed_cook_result(const HAPI_Session *session, HAPI_NodeId node_id)
{
	if (node_id < 0)
		return std::string();

	int buffer_length = 0;
	if (HoudiniApi::ComposeNodeCookResult(session, node_id, HAPI_STATUSVERBOSITY_ALL, &buffer_length) != HAPI_RESULT_SUCCESS)
		return std::string();

	return read_hapi_string(buffer_length, [&](char *buffer, int length) { return HoudiniApi::GetComposedNodeCookResult(session, buffer, length); });
}

bool save_to_hip(const HAPI_Session *session, const std::string &filename)
{
	HAPI_Result result = HoudiniApi::SaveHIPFile(session, filename.c_str(), /*lock_nodes=*/false);
	return result == HAPI_RESULT_SUCCESS;
}

HAPI_NodeId get_parent_node_id(const HAPI_Session *session, const HAPI_NodeId &node_id)
{
	HAPI_NodeId parent_id = -1;
	if (node_id >= 0)
	{
		HAPI_NodeInfo node_info;
		if (HAPI_RESULT_SUCCESS == HoudiniApi::GetNodeInfo(session, node_id, &node_info))
			parent_id = node_info.parentId;
	}

	return parent_id;
}

} // namespace Hapi
} // namespace Util
} // namespace GodotHAPI
