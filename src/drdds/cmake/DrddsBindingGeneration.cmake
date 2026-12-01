# On this Jazzy version all .msg and .srv IDLs exist at configure time.
# Keep the official generator, templates, command, and complete input file list.
# The original target also waits for all native backends, which only consume
# these inputs. Other ROS versions retain their installed rules.
function(drdds_binding_generator_directory result)
  set(${result} "" PARENT_SCOPE)
  if(NOT "$ENV{ROS_DISTRO}" STREQUAL "jazzy" OR NOT BUILD_PLATFORM STREQUAL "arm")
    return()
  endif()
  set(command_file "${rosidl_generator_py_DIR}/custom_command.cmake")
  set(extension_file "${rosidl_generator_py_DIR}/rosidl_generator_py_generate_interfaces.cmake")
  if(NOT EXISTS "${command_file}" OR NOT EXISTS "${extension_file}")
    return()
  endif()
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${command_file}" "${extension_file}")
  file(SHA256 "${command_file}" command_hash)
  file(SHA256 "${extension_file}" extension_hash)
  if(NOT command_hash STREQUAL "82ab0f383ceb29db01522f27acc6edd4bec85aef2dbeaa09a311010bfba9777e"
     OR NOT extension_hash STREQUAL "0d1f8aa066e6489aa33fa43176e36fbdc5ec4ee53ffe457760dae2cf254da33b")
    return()
  endif()

  set(rule_dir "${CMAKE_CURRENT_BINARY_DIR}/drdds_binding_rule")
  file(MAKE_DIRECTORY "${rule_dir}")
  file(READ "${extension_file}" extension)
  string(REPLACE "  ament_python_install_package("
    "  include(\"${CMAKE_CURRENT_SOURCE_DIR}/cmake/DrddsEggInfo.cmake\")\n  drdds_install_generated_package("
    extension "${extension}")
  file(WRITE "${rule_dir}/rosidl_generator_py_generate_interfaces.cmake" "${extension}")
  file(READ "${command_file}" contents)
  # Input IDLs from .action may be produced in a different build subdirectory.
  # Keep the upstream target barrier for any future extension using such inputs.
  set(check_inputs [=[
set(_drdds_order_dependency "")
foreach(_drdds_idl IN LISTS rosidl_generate_interfaces_ABS_IDL_FILES)
  if(NOT EXISTS "${_drdds_idl}" OR NOT _drdds_idl MATCHES "/(msg|srv)/[^/]+\\.idl$")
    set(_drdds_order_dependency "${rosidl_generate_interfaces_TARGET}")
    break()
  endif()
endforeach()
]=])
  string(REPLACE [=[DEPENDS ${target_dependencies} ${rosidl_generate_interfaces_TARGET}]=]
    [=[DEPENDS ${target_dependencies} ${generator_arguments_file} ${_drdds_order_dependency}]=]
    contents "${contents}")
  file(WRITE "${rule_dir}/custom_command.cmake" "${check_inputs}\n${contents}")
  set(${result} "${rule_dir}" PARENT_SCOPE)
endfunction()
