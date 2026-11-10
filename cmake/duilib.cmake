# Builds DuiLib_Ultimate (third_party/duilib, pinned submodule) as a static library.
# Local modifications live in patches/duilib/*.patch and are applied at configure time.

set(DUILIB_ROOT "${CMAKE_SOURCE_DIR}/third_party/duilib")
set(DUILIB_SRC "${DUILIB_ROOT}/DuiLib")

if(NOT EXISTS "${DUILIB_SRC}/UIlib.h")
  message(FATAL_ERROR "third_party/duilib is missing. Run: git submodule update --init --recursive")
endif()

# Apply patches (idempotent: skip patches that are already applied).
find_package(Git REQUIRED)
file(GLOB DUILIB_PATCHES "${CMAKE_SOURCE_DIR}/patches/duilib/*.patch")
list(SORT DUILIB_PATCHES)
foreach(patch IN LISTS DUILIB_PATCHES)
  execute_process(
    COMMAND "${GIT_EXECUTABLE}" apply --reverse --check --ignore-whitespace "${patch}"
    WORKING_DIRECTORY "${DUILIB_ROOT}"
    RESULT_VARIABLE already_applied OUTPUT_QUIET ERROR_QUIET)
  if(already_applied EQUAL 0)
    message(STATUS "duilib patch already applied: ${patch}")
  else()
    execute_process(
      COMMAND "${GIT_EXECUTABLE}" apply --ignore-whitespace "${patch}"
      WORKING_DIRECTORY "${DUILIB_ROOT}"
      RESULT_VARIABLE apply_result ERROR_VARIABLE apply_error)
    if(NOT apply_result EQUAL 0)
      message(FATAL_ERROR "Failed to apply ${patch}: ${apply_error}")
    endif()
    message(STATUS "duilib patch applied: ${patch}")
  endif()
endforeach()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${DUILIB_PATCHES})

file(GLOB DUILIB_SOURCES CONFIGURE_DEPENDS
  "${DUILIB_SRC}/*.cpp"
  "${DUILIB_SRC}/Core/*.cpp"
  "${DUILIB_SRC}/Control/*.cpp"
  "${DUILIB_SRC}/Layout/*.cpp"
  "${DUILIB_SRC}/Utils/*.cpp")
# Note: ActiveX / Flash / WebBrowser sources stay in the build because Core/ControlFactory.cpp
# registers them by name; WebView2Loader.dll is only loaded at runtime if a WebBrowser control is used
# (never, in this project).

add_library(duilib STATIC ${DUILIB_SOURCES})
target_include_directories(duilib PUBLIC "${DUILIB_SRC}")
target_compile_definitions(duilib
  PUBLIC UILIB_STATIC
  PRIVATE _CRT_SECURE_NO_WARNINGS _CRT_NON_CONFORMING_SWPRINTFS _HAS_STD_BYTE=0)
# Upstream sources are GBK (code page 936) encoded.
target_compile_options(duilib PRIVATE /source-charset:.936 /execution-charset:.936 /W1 /wd4996 /wd4010 /wd4819 /wd4091 /MP)
target_link_libraries(duilib PUBLIC comctl32 gdiplus msimg32 imm32 winmm)
