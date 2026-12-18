# Only use the preconverted file on the same, verified Jazzy ament rule.
# Normal reconfiguration and nonstandard packages still run ament_package_xml.
set(_s10_converter "${ament_cmake_core_DIR}/core/package_xml_2_cmake.py")
if(NOT _s10_converter STREQUAL "/opt/ros/jazzy/share/ament_cmake_core/cmake/core/package_xml_2_cmake.py"
   OR NOT EXISTS "${ament_cmake_core_DIR}/core/ament_package_xml.cmake"
   OR DEFINED _AMENT_PACKAGE_NAME OR NOT DEFINED ENV{S10_WORKSPACE_PROBE})
  return()
endif()
file(SHA256 "${ament_cmake_core_DIR}/core/ament_package_xml.cmake" _s10_rule)
if(NOT _s10_rule STREQUAL "49c08073364cf29d54dcc441e78cf81c6480065a4f4cd47ddf8baa35aa1a83ee")
  return()
endif()
file(SHA256 "${PROJECT_SOURCE_DIR}/package.xml" _s10_digest)
get_filename_component(_s10_name "${PROJECT_SOURCE_DIR}" NAME)
set(_s10_manifest "$ENV{S10_WORKSPACE_PROBE}.${_s10_name}.${_s10_digest}.cmake")
if(EXISTS "${_s10_manifest}")
  # Preserve the input stamps used by ament to trigger reconfiguration.
  stamp("${PROJECT_SOURCE_DIR}/package.xml")
  stamp("${_s10_converter}")
  set(_s10_metadata "${CMAKE_CURRENT_BINARY_DIR}/ament_cmake_core/package.cmake")
  file(COPY_FILE "${_s10_manifest}" "${_s10_metadata}")
  include("${_s10_metadata}")
  if(NOT _AMENT_PACKAGE_NAME STREQUAL PROJECT_NAME)
    message(FATAL_ERROR "Unexpected project name in ${PROJECT_SOURCE_DIR}/package.xml")
  endif()
  message(STATUS "Prepared manifest for ${PROJECT_NAME}")
endif()
