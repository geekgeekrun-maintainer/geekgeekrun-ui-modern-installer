#pragma once

#include <string>
#include <utility>
#include <vector>

// GA4 Measurement Protocol reporter for the installer / uninstaller (specs/021-installer-analytics).
namespace dui::analytics {

bool Init(const std::wstring& measurementId, const std::wstring& apiSecret,
          const std::wstring& appVersion, const std::wstring& appBuildHash,
          const std::wstring& installerVersion, const std::wstring& installerCommitHash,
          const std::wstring& installType, bool testHooks);
void SetMode(const std::wstring& mode);

using Params = std::vector<std::pair<std::wstring, std::wstring>>;
bool Track(const std::wstring& name, const Params& params);
bool TrackKv(const std::wstring& name, const std::wstring& params);

void Flush(int timeoutMs);
void Shutdown();

}  // namespace dui::analytics
