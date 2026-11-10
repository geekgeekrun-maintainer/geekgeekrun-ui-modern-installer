#pragma once

#include <string>

// Install-path text rules checked by the plugin before NSIS validation (data-model §1, FR-012).
// Disk space / write permission checks live in NSIS (installer/include/Validate.nsh).
namespace dui::core {

enum class PathError {
    Ok,
    Empty,
    NotAbsolute,    // must be X:\... or \\server\share\...
    IllegalChar,    // <>"|?* , ':' outside the drive spec, control chars, reserved names, trailing dot/space
    DriveRootOnly,  // X:\ alone
    TooLong,        // > kMaxPathLength characters (leaves room for files below the install dir)
};

constexpr size_t kMaxPathLength = 240;

// Trims whitespace, converts '/' to '\', collapses repeated separators (keeping a leading UNC "\\")
// and removes a trailing '\' except after a drive letter ("C:\").
std::wstring NormalizePath(const std::wstring& path);

// Normalizes, then validates.
PathError ValidatePath(const std::wstring& path);

// Appends "\<dirName>" unless the last component already equals dirName (case-insensitive).
std::wstring AppendProductDir(const std::wstring& selected, const std::wstring& dirName);

}  // namespace dui::core
