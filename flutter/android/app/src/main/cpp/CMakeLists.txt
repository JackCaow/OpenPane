cmake_minimum_required(VERSION 3.22)
project(openpane_ffi LANGUAGES CXX)

set(OPENPANE_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../ffi/native")
add_library(openpane_ffi SHARED "${OPENPANE_NATIVE_DIR}/openpane_ffi.cpp" openpane_android.cpp)
target_include_directories(openpane_ffi PRIVATE "${OPENPANE_LOK_INCLUDE_DIR}")
target_compile_features(openpane_ffi PRIVATE cxx_std_17)
set_target_properties(openpane_ffi PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_link_libraries(openpane_ffi PRIVATE dl log)
