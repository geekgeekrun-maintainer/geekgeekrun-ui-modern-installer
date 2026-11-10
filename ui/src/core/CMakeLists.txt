# duicore: pure logic with no Win32 UI / Duilib dependency, unit-tested by tests/unit.
file(GLOB DUICORE_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*.cpp" "${CMAKE_CURRENT_SOURCE_DIR}/*.h")
add_library(duicore STATIC ${DUICORE_SOURCES})
target_include_directories(duicore PUBLIC "${CMAKE_SOURCE_DIR}/ui/src")
target_compile_options(duicore PRIVATE /utf-8 /W4 /WX)
# PRIVATE: GDI+ / DuiLib headers in dependents need the min/max macros.
target_compile_definitions(duicore PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
