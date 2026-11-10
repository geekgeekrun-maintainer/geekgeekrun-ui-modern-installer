# Spike R5 (T010): layered-window animation performance probe.
add_executable(layered_perf layered_perf.cpp)
target_link_libraries(layered_perf PRIVATE duilib)
target_compile_definitions(layered_perf PRIVATE _HAS_STD_BYTE=0)
target_compile_options(layered_perf PRIVATE /utf-8 /W3 /wd4828)
