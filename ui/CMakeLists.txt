# DuiInstaller.dll: NSIS plugin (Win32, Unicode, /MT) presenting the modern UI with DuiLib.

file(GLOB_RECURSE DUIINSTALLER_SOURCES CONFIGURE_DEPENDS
  "${CMAKE_CURRENT_SOURCE_DIR}/src/plugin/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/src/plugin/*.h"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/app/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/src/app/*.h"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/controls/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/src/controls/*.h"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/dpi/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/src/dpi/*.h"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/a11y/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/src/a11y/*.h")

# Skin: ui/skin/** -> build/<preset>/skin.zip -> embedded as RCDATA.
set(SKIN_ZIP "${CMAKE_BINARY_DIR}/skin.zip")
file(GLOB_RECURSE SKIN_FILES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/skin/*")
add_custom_command(
  OUTPUT "${SKIN_ZIP}"
  COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${CMAKE_SOURCE_DIR}/scripts/pack-skin.ps1"
          -SkinDir "${CMAKE_CURRENT_SOURCE_DIR}/skin" -OutFile "${SKIN_ZIP}"
  DEPENDS ${SKIN_FILES} "${CMAKE_SOURCE_DIR}/scripts/pack-skin.ps1"
  COMMENT "Packing skin.zip"
  VERBATIM)
add_custom_target(skin_zip DEPENDS "${SKIN_ZIP}")

configure_file("${CMAKE_CURRENT_SOURCE_DIR}/res/DuiInstaller.rc.in" "${CMAKE_CURRENT_BINARY_DIR}/DuiInstaller.rc" @ONLY)
set_source_files_properties("${CMAKE_CURRENT_BINARY_DIR}/DuiInstaller.rc" PROPERTIES OBJECT_DEPENDS "${SKIN_ZIP}")

add_library(DuiInstaller SHARED
  ${DUIINSTALLER_SOURCES}
  "${CMAKE_SOURCE_DIR}/third_party/nsis-pluginapi/pluginapi.c"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/plugin/DuiInstaller.def"
  "${CMAKE_CURRENT_BINARY_DIR}/DuiInstaller.rc")
add_dependencies(DuiInstaller skin_zip)
set_target_properties(DuiInstaller PROPERTIES OUTPUT_NAME "DuiInstaller" PREFIX "")
target_include_directories(DuiInstaller PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/src"
  "${CMAKE_CURRENT_SOURCE_DIR}/res"
  "${CMAKE_SOURCE_DIR}/third_party/nsis-pluginapi")
target_compile_definitions(DuiInstaller PRIVATE _HAS_STD_BYTE=0 _CRT_SECURE_NO_WARNINGS)
target_compile_options(DuiInstaller PRIVATE $<$<COMPILE_LANGUAGE:CXX>:/utf-8 /W4 /wd4100 /wd4458 /wd4456 /wd4457 /wd4828 /MP>)
target_link_libraries(DuiInstaller PRIVATE duilib duicore oleacc oleaut32 ole32 uuid shlwapi shcore dwmapi uxtheme
  uiautomationcore "${WEBVIEW2_LOADER_LIB}" version)
# Keep the DLL small: no debug info in Release, strip unused code.
target_link_options(DuiInstaller PRIVATE $<$<CONFIG:Release>:/OPT:REF /OPT:ICF>)
