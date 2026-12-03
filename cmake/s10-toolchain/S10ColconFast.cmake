# Opt-in configuration for the standard colcon build of the two S10 packages.
if(NOT PROJECT_NAME MATCHES "^(drdds|s10_sdk_deploy)$" OR
   NOT BUILD_PLATFORM STREQUAL "arm" OR NOT CMAKE_GENERATOR STREQUAL "Ninja" OR
   NOT "$ENV{ROS_DISTRO}" STREQUAL "jazzy" OR CMAKE_CROSSCOMPILING OR
   NOT CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
  return()
endif()

set(_s10_toolchain "$ENV{S10_WORKSPACE_TOOLCHAIN}")
if(NOT _s10_toolchain)
  get_filename_component(_s10_root "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
  foreach(_candidate "${_s10_root}/toolchain" "${_s10_root}/../toolchain")
    if(EXISTS "${_candidate}/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1")
      get_filename_component(_s10_toolchain "${_candidate}" REALPATH)
      break()
    endif()
  endforeach()
endif()

find_program(_s10_colcon_lld NAMES ld.lld HINTS "$ENV{S10_LLD_BIN_DIR}" "${_s10_toolchain}" NO_CACHE)
if(_s10_colcon_lld)
  set(S10_LLD "${_s10_colcon_lld}" CACHE FILEPATH "LLD for the S10 application")
  set(DRDDS_LLD_EXECUTABLE "${_s10_colcon_lld}" CACHE FILEPATH "LLD for the drdds libraries")
  set(DRDDS_USE_LLD ON CACHE BOOL "Use LLD for the drdds libraries")
  include("${CMAKE_CURRENT_LIST_DIR}/../s10-lld/S10ApplicationLink.cmake")
endif()

if(_s10_toolchain AND EXISTS "${_s10_toolchain}/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1")
  set(DRDDS_NATIVE_GENERATOR_PREFIX "${_s10_toolchain}/prefix" CACHE PATH "Native ROSIDL build tools")
  set(DRDDS_NATIVE_C_TYPESOURCE ON CACHE BOOL "Use the prepared Jazzy C generator")
  if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND EXISTS "${_s10_toolchain}/libjemalloc.so.2")
    set(S10_CC1PLUS_JEMALLOC "${_s10_toolchain}/libjemalloc.so.2" CACHE FILEPATH "Allocator for GCC cc1plus")
    add_compile_options(
      "$<$<COMPILE_LANGUAGE:CXX>:--param=ggc-min-heapsize=1048576>"
      "$<$<COMPILE_LANGUAGE:CXX>:--param=ggc-min-expand=150>")
  endif()
endif()
