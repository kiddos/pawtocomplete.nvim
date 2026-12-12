cmake_minimum_required(VERSION 3.14)
project(pawtocomplete C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -Wall -Wextra")
set(CMAKE_CXX_FLAGS_DEBUG "-O0 -g")
set(CMAKE_CXX_FLAGS_RELEASE "-O3")
set(BUILD_SHARED_LIBS ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(FETCHCONTENT_QUIET FALSE)

include(FetchContent)

find_path(PAW_LUA_INCLUDE_DIR lua.h
  HINTS
    "${CMAKE_BINARY_DIR}/_deps/lua-src"
    "${CMAKE_CURRENT_SOURCE_DIR}/build/_deps/lua-src"
  PATH_SUFFIXES lua5.1 lua51 lua
)

if(NOT PAW_LUA_INCLUDE_DIR)
  FetchContent_Declare(
    lua
    GIT_REPOSITORY https://github.com/lua/lua
    GIT_TAG        v5.1
    GIT_SHALLOW    TRUE
  )
  FetchContent_MakeAvailable(lua)
  set(PAW_LUA_INCLUDE_DIR "${lua_SOURCE_DIR}")
endif()

find_package(absl CONFIG QUIET)
if(NOT TARGET absl::flat_hash_map)
  # after watching https://www.youtube.com/watch?v=ncHmEUmJZf4
  # switching to abseil flat_hash_map instead of using std::unordered_map
  FetchContent_Declare(
    abseil
    GIT_REPOSITORY https://github.com/abseil/abseil-cpp.git
    GIT_TAG        20250512.1
  )
  FetchContent_MakeAvailable(abseil)
endif()

add_library(paw src/paw.cc src/paw_core.cc)
target_include_directories(paw PRIVATE "${PAW_LUA_INCLUDE_DIR}")
target_link_libraries(paw PRIVATE absl::hash absl::flat_hash_map absl::strings)

enable_testing()
add_executable(paw_lfu_test src/lfu_test.cc)
target_include_directories(paw_lfu_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(paw_lfu_test PRIVATE absl::hash absl::flat_hash_map)
add_test(NAME paw_lfu_test COMMAND paw_lfu_test)

add_executable(paw_core_test src/paw_test.cc src/paw_core.cc)
target_include_directories(paw_core_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(paw_core_test PRIVATE absl::hash absl::flat_hash_map)
add_test(NAME paw_core_test COMMAND paw_core_test)
