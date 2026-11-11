cmake_minimum_required(VERSION 3.31)

project(nsis_modern_ui_demo LANGUAGES C CXX)

if(NOT CMAKE_SIZEOF_VOID_P EQUAL 4)
  message(FATAL_ERROR "DuiInstaller must be built for Win32 (x86): NSIS 3.13 installers are x86-unicode.")
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# NOMINMAX is NOT global: DuiLib relies on the min/max macros. Our own targets add it themselves.
add_compile_definitions(UNICODE _UNICODE _WIN32_WINNT=0x0A00 WINVER=0x0A00)

option(BUILD_TESTING "Build unit tests" ON)

include(cmake/duilib.cmake)
include(cmake/webview2.cmake)

add_subdirectory(ui/src/core)
add_subdirectory(ui)
add_subdirectory(hookrunner)
add_subdirectory(demo-app)
add_subdirectory(tests/perf)

if(BUILD_TESTING)
  enable_testing()
  add_subdirectory(tests/unit)
endif()
