cmake_minimum_required(VERSION 3.12)
include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/s10-toolchain/S10BundledTools.cmake" OPTIONAL)
include(cmake/DrddsMakeTimestamps.cmake)
project(drdds)
# Keep newly installed or updated paths visible during incremental builds.
if(NOT DEFINED CMAKE_INSTALL_MESSAGE)
  set(CMAKE_INSTALL_MESSAGE LAZY)
endif()

# The isolated-core launcher is shared by both packages in a complete SDK checkout.
include("${CMAKE_CURRENT_SOURCE_DIR}/../../cmake/S10IsolatedCores.cmake" OPTIONAL)


# Default to C99
if(NOT CMAKE_C_STANDARD)
  set(CMAKE_C_STANDARD 99)
endif()

# Default to C++14
if(NOT CMAKE_CXX_STANDARD)
  set(CMAKE_CXX_STANDARD 14)
endif()

if(CMAKE_COMPILER_IS_GNUCXX OR CMAKE_CXX_COMPILER_ID MATCHES "Clang")
  add_compile_options(-Wall -Wextra -Wpedantic)
endif()

if(POLICY CMP0148)
  cmake_policy(SET CMP0148 OLD)
endif()

find_package(ament_cmake REQUIRED)
find_package(rosidl_default_generators REQUIRED)
find_package(geometry_msgs REQUIRED)
find_package(std_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)

file(GLOB_RECURSE MSG_FILES CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" "msg/*.msg")
file(GLOB_RECURSE SRV_FILES CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" "srv/*.srv")

include(cmake/DrddsBindingGeneration.cmake)
drdds_binding_generator_directory(_drdds_generator_dir)
# CMake 3.28 can cache both native widths for Interpreter alone. Requesting
# the module headers used by these Jazzy bindings records one native ABI.
if(_drdds_generator_dir AND NOT CMAKE_CROSSCOMPILING AND
   CMAKE_VERSION MATCHES "^3[.]28[.]" AND NOT CMAKE_FIND_PACKAGE_PREFER_CONFIG)
  find_file(_drdds_python_finder FindPython3.cmake PATHS ${CMAKE_MODULE_PATH} NO_DEFAULT_PATH NO_CACHE)
  if(NOT _drdds_python_finder AND NOT EXISTS "${CMAKE_FIND_PACKAGE_REDIRECTS_DIR}/python3-config.cmake"
     AND NOT EXISTS "${CMAKE_FIND_PACKAGE_REDIRECTS_DIR}/Python3Config.cmake")
    find_package(Python3 QUIET MODULE COMPONENTS Interpreter Development.Module)
  endif()
endif()
if(_drdds_generator_dir)
  set(_drdds_original_generator_dir "${rosidl_generator_py_DIR}")
  set(rosidl_generator_py_DIR "${_drdds_generator_dir}")
endif()

if(CMAKE_GENERATOR STREQUAL "Unix Makefiles" AND NOT CMAKE_CROSSCOMPILING
   AND NOT DEFINED DRDDS_NATIVE_GENERATOR_PREFIX AND NOT DEFINED ENV{DRDDS_NATIVE_GENERATOR_PREFIX}
   AND EXISTS "${_s10_build_toolchain}/prefix/share/rosidlcpp_generator_c/s10-jazzy-source-v1")
  set(DRDDS_NATIVE_GENERATOR_PREFIX "${_s10_build_toolchain}/prefix" CACHE PATH "Native ROSIDL build tools")
  set(DRDDS_NATIVE_C_TYPESOURCE ON CACHE BOOL "Use the prepared Jazzy C generator")
endif()
include(cmake/DrddsNativeGenerators.cmake)
include(cmake/DrddsSourceScheduling.cmake)
if(_drdds_generator_dir AND _s10_slots AND CMAKE_GENERATOR STREQUAL "Ninja"
   AND NOT AMENT_CMAKE_SYMLINK_INSTALL)
  set(_drdds_binding_hook "${CMAKE_CURRENT_BINARY_DIR}/drdds_binding_rule/install-bindings.cmake")
  install(CODE "include(\"${_drdds_binding_hook}\")\nif(_drdds_install_complete)\n  return()\nendif()")
endif()
include(cmake/DrddsIdlPaths.cmake)
drdds_prepare_idl_paths(_drdds_restore_normalizer)

rosidl_generate_interfaces(${PROJECT_NAME}
  ${MSG_FILES}
  ${SRV_FILES}
  DEPENDENCIES geometry_msgs std_msgs sensor_msgs
)
if(_drdds_restore_normalizer)
  include("${_drdds_restore_normalizer}")
endif()
if(_drdds_binding_hook)
  get_property(_drdds_interpreter DIRECTORY PROPERTY DRDDS_INSTALL_INTERPRETER)
  get_property(_drdds_site DIRECTORY PROPERTY DRDDS_INSTALL_SITE)
  configure_file(cmake/DrddsInstallBindings.cmake.in "${_drdds_binding_hook}" @ONLY)
endif()
# ament stages the generated Python package before it runs setuptools.
# Both the copied and symlinked variants must see the complete module tree.
if(TARGET ${PROJECT_NAME}__py)
  foreach(task IN ITEMS copy symlink)
    if(TARGET ament_cmake_python_${task}_${PROJECT_NAME})
      add_dependencies(ament_cmake_python_${task}_${PROJECT_NAME} ${PROJECT_NAME}__py)
    endif()
  endforeach()
endif()

if(_drdds_generator_dir)
  set(rosidl_generator_py_DIR "${_drdds_original_generator_dir}")
endif()

# The generated serializers for different messages include the same middleware
# headers. Batch within each library to preserve its ABI and installed targets.
set(_batch_default OFF)
set(_drdds_batch_size 8)
if("$ENV{ROS_DISTRO}" STREQUAL "jazzy")
  set(_batch_default ON)
  # Measured on 106 with four build jobs. Each backend still produces its own library.
  set(_drdds_batch_size 32)
endif()
option(DRDDS_BATCH_TYPESUPPORT "Batch generated type support translation units" ${_batch_default})
if(DRDDS_BATCH_TYPESUPPORT AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.16)
  foreach(backend IN ITEMS typesupport_c typesupport_cpp typesupport_introspection_c typesupport_fastrtps_c typesupport_fastrtps_cpp)
    set(target "${PROJECT_NAME}__rosidl_${backend}")
    if(TARGET "${target}")
      set_target_properties("${target}" PROPERTIES UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE ${_drdds_batch_size})
    endif()
  endforeach()
  set(introspection "${PROJECT_NAME}__rosidl_typesupport_introspection_cpp")
  if(TARGET "${introspection}")
    if("$ENV{ROS_DISTRO}" STREQUAL "jazzy")
      # In a unity file, a nested message can be used before its generated
      # specialization is defined. Declare every local message up front.
      set(declarations "#pragma once\n#include <rosidl_typesupport_introspection_cpp/message_type_support_decl.hpp>\n")
      set(specializations "")
      foreach(msg IN LISTS MSG_FILES)
        get_filename_component(type_name "${msg}" NAME_WE)
        string_camel_case_to_lower_case_underscore("${type_name}" type_file)
        string(APPEND declarations "#include <${PROJECT_NAME}/msg/detail/${type_file}__struct.hpp>\n")
        string(APPEND specializations
          "template<> ROSIDL_TYPESUPPORT_INTROSPECTION_CPP_PUBLIC const rosidl_message_type_support_t *get_message_type_support_handle<::${PROJECT_NAME}::msg::${type_name}>();\n")
      endforeach()
      set(header "${CMAKE_CURRENT_BINARY_DIR}/drdds_introspection_declarations.hpp")
      file(GENERATE OUTPUT "${header}" CONTENT
        "${declarations}namespace rosidl_typesupport_introspection_cpp {\n${specializations}}\n")
      set_target_properties("${introspection}" PROPERTIES UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE ${_drdds_batch_size}
        UNITY_BUILD_CODE_BEFORE_INCLUDE "#include \"${header}\"")
    else()
      target_precompile_headers("${introspection}"
        PRIVATE <string> <vector> <rosidl_typesupport_introspection_cpp/message_introspection.hpp>)
    endif()
  endif()
endif()

if(DRDDS_BATCH_TYPESUPPORT AND "$ENV{ROS_DISTRO}" STREQUAL "jazzy" AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.18)
  set(_ct "${PROJECT_NAME}__rosidl_generator_c")
  if(TARGET "${_ct}")
    get_target_property(_cs "${_ct}" SOURCES)
    foreach(_file IN LISTS _cs)
      if(_file MATCHES "__description\\.c$")
        # Jazzy type descriptions declare file-local names shared by different types.
        set_source_files_properties("${_file}" PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)
      endif()
    endforeach()
    set_target_properties("${_ct}" PROPERTIES UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE ${_drdds_batch_size})
    if(DRDDS_NATIVE_C_TYPESOURCE AND BUILD_PLATFORM STREQUAL "arm")
      include(cmake/DrddsDescriptionBatches.cmake)
      drdds_batch_message_descriptions("${_ct}")
    endif()
  endif()
  if(TARGET "${PROJECT_NAME}__rosidl_generator_py")
    set_target_properties("${PROJECT_NAME}__rosidl_generator_py" PROPERTIES UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE ${_drdds_batch_size})
  endif()
endif()

ament_export_dependencies(rosidl_default_runtime)
ament_package()


if(COMMAND drdds_finalize_native_install)
  drdds_finalize_native_install()
endif()

if("$ENV{S10_OVERLAP_ACTIVE}" STREQUAL "1")
  set(S10_EXPORT_BUILD_PACKAGE ON CACHE INTERNAL "Keep the local consumer exports current")
endif()
if(S10_EXPORT_BUILD_PACKAGE)
  include("${CMAKE_CURRENT_SOURCE_DIR}/../../tools/s10-parallel/ExportDrdds.cmake")
endif()

if(DEFINED _drdds_make_lld)
  set(DRDDS_USE_LLD "${_drdds_make_lld}")
  set(DRDDS_LLD_EXECUTABLE "${_s10_bundle}/ld.lld")
else()
  option(DRDDS_USE_LLD "Link the drdds interface libraries and binding modules with LLVM LLD" OFF)
endif()
if(DRDDS_USE_LLD)
  if(CMAKE_VERSION VERSION_LESS 3.13)
    message(FATAL_ERROR "DRDDS_USE_LLD needs target_link_options (CMake 3.13 or newer)")
  endif()
  find_program(DRDDS_LLD_EXECUTABLE NAMES ld.lld HINTS "$ENV{S10_LLD_BIN_DIR}")
  if(NOT DRDDS_LLD_EXECUTABLE)
    message(FATAL_ERROR "Set S10_LLD_BIN_DIR to the directory containing ld.lld or add it to PATH")
  endif()
  get_filename_component(_drdds_linker_dir "${DRDDS_LLD_EXECUTABLE}" DIRECTORY)
  get_property(_drdds_targets DIRECTORY PROPERTY BUILDSYSTEM_TARGETS)
  foreach(_target IN LISTS _drdds_targets)
    get_target_property(_kind "${_target}" TYPE)
    if(_kind MATCHES "^(SHARED_LIBRARY|MODULE_LIBRARY)$")
      # Each link already occupies a build job on the four-core target.
      target_link_options("${_target}" PRIVATE "-B${_drdds_linker_dir}/" -fuse-ld=lld
        "LINKER:--threads=1,--build-id=sha1")
    endif()
  endforeach()
endif()
