# WebView2 SDK (specs/004-agreement-dialog research R2 / R8): only the static loader is used, so setup.exe does not
# ship WebView2Loader.dll. The pinned package comes from the local NuGet cache, or is downloaded from nuget.org and
# verified against its SHA-512. Override with -DWEBVIEW2_SDK_DIR=<extracted package>.

set(WEBVIEW2_VERSION "1.0.2903.40")
set(WEBVIEW2_SHA512
  "a432d2ae9ca66b7c723865e5c37028c32ed771e05d7896ee919cca2d574f085bf27e79fc3eb08bca5327e9ce39ea36b44dc38e6a5f0875009538d0d153638693")

if(NOT WEBVIEW2_SDK_DIR)
  set(_wv2_cache "$ENV{USERPROFILE}/.nuget/packages/microsoft.web.webview2/${WEBVIEW2_VERSION}")
  if(EXISTS "${_wv2_cache}/build/native/x86/WebView2LoaderStatic.lib")
    set(WEBVIEW2_SDK_DIR "${_wv2_cache}")
  else()
    set(_wv2_dir "${CMAKE_SOURCE_DIR}/build/_deps/webview2-${WEBVIEW2_VERSION}")
    if(NOT EXISTS "${_wv2_dir}/build/native/x86/WebView2LoaderStatic.lib")
      set(_wv2_pkg "${CMAKE_SOURCE_DIR}/build/_deps/microsoft.web.webview2.${WEBVIEW2_VERSION}.nupkg")
      message(STATUS "Downloading Microsoft.Web.WebView2 ${WEBVIEW2_VERSION}")
      file(DOWNLOAD "https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/${WEBVIEW2_VERSION}" "${_wv2_pkg}"
           EXPECTED_HASH SHA512=${WEBVIEW2_SHA512} TLS_VERIFY ON STATUS _wv2_status)
      list(GET _wv2_status 0 _wv2_code)
      if(NOT _wv2_code EQUAL 0)
        message(FATAL_ERROR "WebView2 SDK download failed: ${_wv2_status}. Pass -DWEBVIEW2_SDK_DIR=<extracted package>.")
      endif()
      file(ARCHIVE_EXTRACT INPUT "${_wv2_pkg}" DESTINATION "${_wv2_dir}" PATTERNS "build/native/x86/*" "LICENSE.txt")
    endif()
    set(WEBVIEW2_SDK_DIR "${_wv2_dir}")
  endif()
endif()

set(WEBVIEW2_LOADER_LIB "${WEBVIEW2_SDK_DIR}/build/native/x86/WebView2LoaderStatic.lib")
if(NOT EXISTS "${WEBVIEW2_LOADER_LIB}")
  message(FATAL_ERROR "WebView2LoaderStatic.lib not found under WEBVIEW2_SDK_DIR=${WEBVIEW2_SDK_DIR}")
endif()
message(STATUS "WebView2 SDK: ${WEBVIEW2_SDK_DIR}")
