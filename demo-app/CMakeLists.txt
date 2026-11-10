add_executable(abcd WIN32 main.cpp app.manifest)
target_compile_options(abcd PRIVATE /utf-8 /W4)
set_target_properties(abcd PROPERTIES OUTPUT_NAME "abcd")
