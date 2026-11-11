# HookRunner.dll: UI-less NSIS plugin that runs lifecycle hook commands (specs/003-lifecycle-hooks).
# Loaded in silent mode too, so it must not depend on DuiLib or DuiInstaller.dll (Constitution I).

# Pure logic, shared with the unit tests.
add_library(hookcore STATIC src/core/TextDecode.cpp src/core/HookIni.cpp)
target_include_directories(hookcore PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_compile_definitions(hookcore PUBLIC NOMINMAX)
target_compile_options(hookcore PRIVATE /utf-8 /W4)

add_library(HookRunner SHARED
  src/exports.cpp
  src/Process.cpp
  "${CMAKE_SOURCE_DIR}/third_party/nsis-pluginapi/pluginapi.c"
  HookRunner.def)
set_target_properties(HookRunner PROPERTIES OUTPUT_NAME "HookRunner" PREFIX "")
target_include_directories(HookRunner PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src" "${CMAKE_SOURCE_DIR}/third_party/nsis-pluginapi")
target_compile_options(HookRunner PRIVATE $<$<COMPILE_LANGUAGE:CXX>:/utf-8 /W4 /wd4100>)
target_link_libraries(HookRunner PRIVATE hookcore)
target_link_options(HookRunner PRIVATE $<$<CONFIG:Release>:/OPT:REF /OPT:ICF>)
