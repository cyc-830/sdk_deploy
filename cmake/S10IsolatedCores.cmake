# CMake project hook for ARM builds started on the four isolated RK3588 big cores.
if(NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux" OR NOT BUILD_PLATFORM STREQUAL "arm")
  return()
endif()
if(CMAKE_VERSION VERSION_LESS 3.15 OR NOT CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
  return()
endif()
if(NOT PROJECT_NAME MATCHES "^(drdds|s10_sdk_deploy)$")
  return()
endif()
if(NOT EXISTS "/sys/devices/system/cpu/isolated" OR NOT EXISTS "/proc/self/status")
  return()
endif()
file(READ "/sys/devices/system/cpu/isolated" _s10_isolated)
string(STRIP "${_s10_isolated}" _s10_isolated)
file(STRINGS "/proc/self/status" _s10_mask REGEX "^Cpus_allowed_list:")
# An early consumer configuration occupies one slot in the same four-core jobserver.
set(_s10_nested_slot FALSE)
if("$ENV{S10_PARENT_BIG4_MASK}" STREQUAL "4-7" AND _s10_mask MATCHES "[ \t](5-7|4,6-7|4-5,7|4-6)$")
  set(_s10_nested_slot TRUE)
endif()
if((PROJECT_NAME STREQUAL "s10_sdk_deploy" OR DEFINED SDK_OUTPUT) AND "$ENV{S10_PARENT_BIG4_MASK}" STREQUAL "4-7"
   AND _s10_mask MATCHES "[ \t][4-7]$")
  set(_s10_nested_slot TRUE)
endif()
if(NOT _s10_isolated STREQUAL "4-7" OR (NOT _s10_mask MATCHES "[ \t]4-7$" AND NOT _s10_nested_slot))
  return()
endif()
# Reuse the native GCC settings of the Ninja build for the four-core Make
# application when drdds has already prepared the bundled compiler allocator.
# Keep explicit toolchain choices and small-memory environments untouched.
if(PROJECT_NAME STREQUAL "s10_sdk_deploy" AND CMAKE_GENERATOR STREQUAL "Unix Makefiles"
   AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND NOT CMAKE_CROSSCOMPILING
   AND "$ENV{ROS_DISTRO}" STREQUAL "jazzy" AND NOT DEFINED S10_CC1PLUS_JEMALLOC
   AND NOT CMAKE_CXX_FLAGS MATCHES "ggc-min-|-wrapper" AND EXISTS "/proc/meminfo")
  set(_s10_make_tools "$ENV{S10_WORKSPACE_TOOLCHAIN}")
  if(NOT _s10_make_tools)
    set(_s10_make_tools "${CMAKE_CURRENT_LIST_DIR}/../toolchain/jazzy-arm64-v1")
  endif()
  file(STRINGS /proc/meminfo _s10_mem REGEX "^MemAvailable:")
  string(REGEX MATCH "[0-9]+" _s10_available_kib "${_s10_mem}")
  if(_s10_available_kib GREATER_EQUAL 6291456
     AND EXISTS "${_s10_make_tools}/libjemalloc.so.2")
    set(S10_CC1PLUS_JEMALLOC "${_s10_make_tools}/libjemalloc.so.2")
    add_compile_options(
      "$<$<COMPILE_LANGUAGE:CXX>:--param=ggc-min-heapsize=1048576>"
      "$<$<COMPILE_LANGUAGE:CXX>:--param=ggc-min-expand=150>")
  endif()
endif()

# This setting only changes the compiler process on a native GNU build.
if(S10_CC1PLUS_JEMALLOC AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND NOT CMAKE_CROSSCOMPILING)
  get_filename_component(_s10_allocator "${S10_CC1PLUS_JEMALLOC}" REALPATH)
  set(_s10_wrapper "${CMAKE_CURRENT_LIST_DIR}/s10-cc1plus-allocator")
  if(NOT EXISTS "${_s10_allocator}" OR IS_DIRECTORY "${_s10_allocator}" OR
     _s10_allocator MATCHES "[,: \t]" OR _s10_wrapper MATCHES ",")
    message(FATAL_ERROR "S10_CC1PLUS_JEMALLOC requires a loadable library path without commas, colons, or whitespace")
  endif()
  add_compile_options("$<$<COMPILE_LANGUAGE:CXX>:-wrapper>"
    "$<$<COMPILE_LANGUAGE:CXX>:${_s10_wrapper},${_s10_allocator}>")
elseif(DEFINED SDK_OUTPUT AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND NOT CMAKE_CROSSCOMPILING)
  # The joint workspace also supports system GCC without the optional allocator.
  add_compile_options("$<$<COMPILE_LANGUAGE:CXX>:-wrapper>"
    "$<$<COMPILE_LANGUAGE:CXX>:${CMAKE_CURRENT_LIST_DIR}/s10-cc1plus-allocator,->")
endif()

find_program(_s10_taskset taskset)
find_program(_s10_flock flock)
if(NOT _s10_taskset OR NOT _s10_flock)
  return()
endif()
set(_s10_launcher "${CMAKE_CURRENT_LIST_DIR}/s10-build-cpu")
set(_s10_slots "${CMAKE_BINARY_DIR}/.s10-cpu-slots")
file(MAKE_DIRECTORY "${_s10_slots}")
foreach(_s10_lang IN ITEMS C CXX)
  list(PREPEND CMAKE_${_s10_lang}_COMPILER_LAUNCHER "${_s10_launcher}" "${_s10_slots}" compile)
  if(DEFINED SDK_OUTPUT AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.21)
    # On isolated cores the kernel can place all ready linkers on the same
    # busy core. Count them in the workspace's four concurrent jobs, too.
    list(PREPEND CMAKE_${_s10_lang}_LINKER_LAUNCHER "${_s10_launcher}" "${_s10_slots}" link)
  endif()
endforeach()
if(PROJECT_NAME STREQUAL "drdds")
  get_property(_s10_previous DIRECTORY PROPERTY RULE_LAUNCH_CUSTOM)
  if(NOT _s10_previous)
    set_property(DIRECTORY PROPERTY RULE_LAUNCH_CUSTOM
      "\"${_s10_launcher}\" \"${_s10_slots}\" generator")
  endif()
endif()

# Reuse the bundled workspace linker on an uncustomized, native Make build.
# Keep project hooks and explicit toolchain / linker selections in control.
if(CMAKE_GENERATOR STREQUAL "Unix Makefiles" AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.19
   AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND NOT CMAKE_CROSSCOMPILING
   AND "$ENV{ROS_DISTRO}" STREQUAL "jazzy" AND NOT CMAKE_PROJECT_INCLUDE
   AND NOT CMAKE_TOOLCHAIN_FILE AND NOT CMAKE_LINKER_TYPE AND NOT S10_GAMEPAD_ONLY
   AND NOT DEFINED ENV{S10_LLD_BIN_DIR} AND NOT DEFINED ENV{S10_WORKSPACE_NINJA}
   AND "$ENV{LDFLAGS}" STREQUAL "" AND NOT CMAKE_CXX_FLAGS MATCHES "-fuse-ld="
   AND NOT CMAKE_C_FLAGS MATCHES "-fuse-ld=" AND NOT CMAKE_EXE_LINKER_FLAGS
   AND NOT CMAKE_SHARED_LINKER_FLAGS AND NOT CMAKE_MODULE_LINKER_FLAGS)
  get_filename_component(_s10_bundle "${CMAKE_CURRENT_LIST_DIR}/../toolchain/jazzy-arm64-v1" ABSOLUTE)
  if(EXISTS "${_s10_bundle}/.ready" AND EXISTS "${_s10_bundle}/ld.lld"
     AND ("$ENV{S10_WORKSPACE_TOOLCHAIN}" STREQUAL "" OR "$ENV{S10_WORKSPACE_TOOLCHAIN}" STREQUAL "${_s10_bundle}")
     AND EXISTS "${CMAKE_CURRENT_LIST_DIR}/s10-lld/S10ApplicationLink.cmake")
    option(S10_MAKE_LLD "Use the bundled LLD for isolated ARM Make builds" ON)
    if(PROJECT_NAME STREQUAL "drdds" AND NOT DEFINED DRDDS_USE_LLD
       AND NOT DEFINED DRDDS_LLD_EXECUTABLE)
      set(_drdds_make_lld "${S10_MAKE_LLD}")
    elseif(S10_MAKE_LLD AND PROJECT_NAME STREQUAL "s10_sdk_deploy" AND NOT DEFINED S10_LLD)
      set(S10_LLD "${_s10_bundle}/ld.lld")
      include("${CMAKE_CURRENT_LIST_DIR}/s10-lld/S10ApplicationLink.cmake")
    endif()
  endif()
endif()
