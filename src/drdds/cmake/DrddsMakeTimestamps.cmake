# Unix Makefiles starts one cmake process per secondary ROSIDL output just
# to update its timestamp. Select the GNU Make launcher before project().
set(_drdds_make_dir "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/drdds-make")
if(NOT CMAKE_GENERATOR STREQUAL "Unix Makefiles" OR NOT BUILD_PLATFORM STREQUAL "arm"
   OR NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux" OR CMAKE_VERSION VERSION_LESS 3.21
   OR DEFINED CMAKE_TOOLCHAIN_FILE OR DEFINED ENV{CMAKE_TOOLCHAIN_FILE}
   OR (DEFINED CMAKE_MAKE_PROGRAM AND NOT CMAKE_MAKE_PROGRAM STREQUAL "${_drdds_make_dir}/make")
   OR NOT EXISTS "/sys/devices/system/cpu/isolated" OR NOT EXISTS "/proc/self/status")
  return()
endif()
file(READ "/sys/devices/system/cpu/isolated" _drdds_isolated)
string(STRIP "${_drdds_isolated}" _drdds_isolated)
file(STRINGS "/proc/self/status" _drdds_affinity REGEX "^Cpus_allowed_list:")
if(NOT _drdds_isolated STREQUAL "4-7" OR NOT _drdds_affinity MATCHES "[ \t]4-7$")
  return()
endif()
cmake_host_system_information(RESULT _drdds_host QUERY OS_PLATFORM)
if(NOT _drdds_host MATCHES "^(aarch64|arm64)$")
  return()
endif()

find_program(_drdds_gmake NAMES gmake make NAMES_PER_DIR NO_CACHE)
find_program(_drdds_touch touch NO_CACHE)
if(NOT _drdds_gmake OR NOT _drdds_touch)
  return()
endif()
# Make expands CMAKE_COMMAND in recipes. Leave unusual shell paths to CMake.
foreach(_path IN ITEMS "${_drdds_make_dir}" "${_drdds_gmake}" "${_drdds_touch}" "${CMAKE_COMMAND}")
  if(NOT _path MATCHES "^[/A-Za-z0-9._+-]+$")
    return()
  endif()
endforeach()
execute_process(COMMAND "${_drdds_gmake}" --version OUTPUT_VARIABLE _drdds_version RESULT_VARIABLE _drdds_rc)
if(NOT _drdds_rc EQUAL 0 OR NOT _drdds_version MATCHES "GNU Make")
  return()
endif()
configure_file("${CMAKE_CURRENT_LIST_DIR}/drdds-make.in" "${_drdds_make_dir}/make" @ONLY)
configure_file("${CMAKE_CURRENT_LIST_DIR}/drdds-cmake-command.in" "${_drdds_make_dir}/cmake" @ONLY)
set(CMAKE_MAKE_PROGRAM "${_drdds_make_dir}/make" CACHE FILEPATH "GNU Make launcher for drdds")
