file(GLOB CORE_TEST_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/*.cpp")
add_executable(core_tests ${CORE_TEST_SOURCES})
target_include_directories(core_tests PRIVATE "${CMAKE_SOURCE_DIR}/third_party/doctest")
target_link_libraries(core_tests PRIVATE duicore hookcore)
target_compile_options(core_tests PRIVATE /utf-8 /W4)
add_test(NAME core_tests COMMAND core_tests)

# The message pump is Win32 + DuiLib (TranslateMessage), so it gets an executable of its own instead of
# joining the pure-logic core_tests above; win32/ keeps it out of that target's glob.
add_executable(modal_loop_tests
  main.cpp
  win32/modal_loop_tests.cpp
  "${CMAKE_SOURCE_DIR}/ui/src/app/ModalLoop.cpp")
target_include_directories(modal_loop_tests PRIVATE
  "${CMAKE_SOURCE_DIR}/third_party/doctest"
  "${CMAKE_SOURCE_DIR}/ui/src")
target_link_libraries(modal_loop_tests PRIVATE duilib "${WEBVIEW2_LOADER_LIB}")
target_compile_definitions(modal_loop_tests PRIVATE _HAS_STD_BYTE=0)
target_compile_options(modal_loop_tests PRIVATE /utf-8 /W3 /wd4828)
add_test(NAME modal_loop_tests COMMAND modal_loop_tests)
