#pragma once

#include <string>
#include <utility>
#include <vector>

// Pure helpers around the hook context / result INI data (contracts/hook-io.md, data-model §3–§4).
namespace hookrunner::core {

using KeyValues = std::vector<std::pair<std::wstring, std::wstring>>;

// Parses a GetPrivateProfileSection buffer ("k=v\0k=v\0\0"); lines without '=' are skipped.
KeyValues ParseSectionBuffer(const wchar_t* buffer, size_t size);

// "install_dir" -> "DUI_HOOK_INSTALL_DIR": upper case, every character outside [A-Z0-9_] becomes '_'.
std::wstring EnvName(const std::wstring& key);

// Builds a CreateProcess environment block (double-null terminated): the parent block (as returned by
// GetEnvironmentStrings) with `vars` added or replacing same-named entries (case-insensitive), sorted the
// way Windows expects (case-insensitive by name; the special "=C:" entries first).
std::wstring BuildEnvironmentBlock(const wchar_t* parentBlock, const KeyValues& vars);

// Splits "a, b,c" into {"a","b","c"} (empty items dropped).
std::vector<std::wstring> SplitList(const std::wstring& list);

// Result merge (research R5): `[result]` pairs of hook `hook` ->
//   results: "<hook>.<key>" = value for every key except message / action / keep.*
//   kept:    "<key>" = value for "keep.<key>" and for every key named in `keepKeys`
struct MergeOutput {
    KeyValues results;
    KeyValues kept;
};
MergeOutput MergeResult(const std::wstring& hook, const KeyValues& result, const std::vector<std::wstring>& keepKeys);

}  // namespace hookrunner::core
