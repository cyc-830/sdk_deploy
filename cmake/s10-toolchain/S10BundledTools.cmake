# Resolve the bundled build tools and select standard Ninja before project().
if(NOT CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR
   OR NOT CMAKE_GENERATOR MATCHES "^(Ninja|Unix Makefiles)$"
   OR NOT BUILD_PLATFORM STREQUAL "arm" OR NOT "$ENV{ROS_DISTRO}" STREQUAL "jazzy")
  return()
endif()

set(_s10_build_toolchain "$ENV{S10_WORKSPACE_TOOLCHAIN}")
if(NOT _s10_build_toolchain)
  execute_process(
    COMMAND bash "${CMAKE_CURRENT_LIST_DIR}/../../tools/s10-workspace/unpack-toolchain.sh"
    OUTPUT_VARIABLE _s10_build_toolchain
    OUTPUT_STRIP_TRAILING_WHITESPACE
    RESULT_VARIABLE _s10_toolchain_status)
  if(NOT _s10_toolchain_status EQUAL 0)
    message(FATAL_ERROR "Could not unpack the bundled S10 build toolchain")
  endif()
  if(_s10_build_toolchain)
    set(ENV{S10_WORKSPACE_TOOLCHAIN} "${_s10_build_toolchain}")
  endif()
endif()

if(CMAKE_GENERATOR STREQUAL "Ninja" AND NOT CMAKE_MAKE_PROGRAM
   AND EXISTS "${_s10_build_toolchain}/bin/ninja-standard")
  set(CMAKE_MAKE_PROGRAM "${_s10_build_toolchain}/bin/ninja-standard" CACHE FILEPATH "Bundled standard Ninja")
endif()
