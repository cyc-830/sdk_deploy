# These two Jazzy generators read IDLs and templates. The generated C++
# files need ROS headers at compile time, after the generator has returned.
if(CMAKE_VERSION VERSION_LESS 3.27 OR NOT CMAKE_GENERATOR STREQUAL "Ninja"
    OR NOT BUILD_PLATFORM STREQUAL "arm" OR NOT "$ENV{ROS_DISTRO}" STREQUAL "jazzy"
    OR DRDDS_NATIVE_GENERATOR_PREFIX OR DEFINED CMAKE_ADD_CUSTOM_COMMAND_DEPENDS_EXPLICIT_ONLY)
  return()
endif()

function(drdds_schedule_source_generator backend expected_digest)
  set(registry AMENT_EXTENSIONS_rosidl_generate_idl_interfaces)
  set(entry "${backend}_generate_interfaces.cmake")
  list(FIND ${registry} "${backend}:${entry}" index)
  set(original "${${backend}_DIR}/${entry}")
  if(index LESS 0 OR NOT EXISTS "${original}")
    return()
  endif()
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${original}")
  file(SHA256 "${original}" digest)
  if(NOT digest STREQUAL expected_digest)
    return()
  endif()

  file(READ "${original}" recipe)
  string(REPLACE [=[  DEPENDS ${target_dependencies}]=]
    [=[  DEPENDS_EXPLICIT_ONLY
  DEPENDS ${target_dependencies} "${generator_arguments_file}"]=] recipe "${recipe}")
  set(output "${CMAKE_CURRENT_BINARY_DIR}/drdds_source_rules/${entry}")
  file(CONFIGURE OUTPUT "${output}" CONTENT "${recipe}" @ONLY)
  file(RELATIVE_PATH rel "${${backend}_DIR}" "${output}")
  list(REMOVE_AT ${registry} ${index})
  list(INSERT ${registry} ${index} "${backend}:${rel}")
  set(${registry} "${${registry}}" PARENT_SCOPE)
endfunction()

drdds_schedule_source_generator(rosidl_typesupport_fastrtps_cpp
  0ce67d28b895a2e8262909dddca9888c3ff5a7b1e6c824d8efcd66d36f438efb)
drdds_schedule_source_generator(rosidl_typesupport_introspection_cpp
  d9b08d4a17400f6b02b3e9e7bfaf6a32b3fda0749005bf690c6e6c4aac77c25e)
