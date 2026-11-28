# Spike R5 (T010): layered-window animation performance probe.
add_executable(layered_perf layered_perf.cpp)
# duilib 的 UIWebBrowser.cpp 在带 WebView2 头文件时直接引用加载器符号（DoCreateControl），
# 所以所有链接 duilib 的可执行文件都必须一起链 WebView2LoaderStatic.lib。
target_link_libraries(layered_perf PRIVATE duilib "${WEBVIEW2_LOADER_LIB}")
target_compile_definitions(layered_perf PRIVATE _HAS_STD_BYTE=0)
target_compile_options(layered_perf PRIVATE /utf-8 /W3 /wd4828)
