cmake_minimum_required(VERSION 3.10)

if(CMAKE_GENERATOR STREQUAL "Ninja")
  include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/s10-toolchain/S10BundledTools.cmake" OPTIONAL)
endif()
project(s10_sdk_deploy LANGUAGES C CXX)

# 设置C++标准
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# 默认构建类型
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
# 警告忽略和编译选项
add_definitions(-w)
add_compile_options(-fPIC)

# 配置选项
set(BUILD_PLATFORM "x86" CACHE STRING "Target platform (x86 or arm)")

# The isolated-core launcher is shared by both packages in a complete SDK checkout.
include("${CMAKE_CURRENT_SOURCE_DIR}/../../cmake/S10IsolatedCores.cmake" OPTIONAL)


if(BUILD_PLATFORM STREQUAL "arm")
  set(CMAKE_CXX_COMPILER "aarch64-linux-gnu-g++") 
endif()

set(THIRD_PARTY ${CMAKE_CURRENT_SOURCE_DIR}/third_party)

include_directories(
  include/types
  include/utils
  interface/robot
  interface/user_command
  interface/network
  state_machine
  run_policy
  ${THIRD_PARTY}/eigen/
  ${THIRD_PARTY}/gamepad/include
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/include
)

# Both the ordinary application and its standalone build tools use these
# linker settings, including the runtime search path of the policy publisher.
set(CMAKE_EXE_LINKER_FLAGS "-Wl,--disable-new-dtags")
set(CMAKE_BUILD_WITH_INSTALL_RPATH TRUE)
set(CMAKE_INSTALL_RPATH_USE_LINK_PATH TRUE)
set(CMAKE_INSTALL_RPATH
  ${THIRD_PARTY}/onnxruntime/${BUILD_PLATFORM}/lib/
  ../lib/onnxruntime/
)

# Neither target uses ROS or this build's generated message types.
if(S10_GAMEPAD_ONLY)
  add_subdirectory(interface)
  include(cmake/PolicyPublisher.cmake)
  return()
endif()

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(std_msgs REQUIRED)
if(DEFINED ENV{S10_DRDDS_BUILD_PACKAGE})
  set(drdds_DIR "$ENV{S10_DRDDS_BUILD_PACKAGE}" CACHE PATH "Local drdds build package" FORCE)
endif()
find_package(drdds REQUIRED)
if(EXISTS "${drdds_DIR}/../CMakeCache.txt" AND drdds_DIR MATCHES "/s10-build-package$")
  include("${CMAKE_CURRENT_SOURCE_DIR}/../../tools/s10-parallel/InstalledRpath.cmake")
endif()

set(S10_EARLY_GAMEPAD_DIR "$ENV{S10_EARLY_GAMEPAD_DIR}" CACHE PATH "Independent native gamepad build directory")
if(S10_EARLY_GAMEPAD_DIR AND BUILD_PLATFORM STREQUAL "arm" AND CMAKE_GENERATOR STREQUAL "Ninja"
    AND NOT CMAKE_CROSSCOMPILING AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.18)
  include(cmake/EarlyGamepad.cmake)
else()
  add_subdirectory(interface)
endif()

# For downstream hardware adapters that only need the base class.
add_library(s10_robot_interface INTERFACE)
target_compile_features(s10_robot_interface INTERFACE cxx_std_17)
target_include_directories(s10_robot_interface INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/interface/robot"
  "${CMAKE_CURRENT_SOURCE_DIR}/include/types"
  "${THIRD_PARTY}/eigen")
target_link_libraries(s10_robot_interface INTERFACE rclcpp::rclcpp)

if(DEFINED SDK_OUTPUT AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.12)
  file(GLOB_RECURSE STATE_MACHINE_SRC CONFIGURE_DEPENDS "state_machine/*.c*")
else()
  file(GLOB_RECURSE STATE_MACHINE_SRC "state_machine/*.c*")
endif()

set(s10_parameters "${CMAKE_CURRENT_SOURCE_DIR}/state_machine/parameters/s10_control_parameters.cpp")
set(s10_connections "${CMAKE_CURRENT_SOURCE_DIR}/state_machine/quadruped_wheel/qw_connections.cpp")
list(REMOVE_ITEM STATE_MACHINE_SRC "${s10_parameters}" "${s10_connections}")
set(s10_control_sources
  "${s10_connections}"
  "${s10_parameters}"
  interface/robot/hardware/s10_hardware.cpp
  interface/robot/hardware/s10_sensors.cpp
  interface/dds_command.cpp
  interface/dds_key_callback.cpp
)
add_library(s10_control STATIC EXCLUDE_FROM_ALL ${s10_control_sources})
ament_target_dependencies(s10_control rclcpp std_msgs drdds)
target_link_libraries(s10_control s10_robot_interface)
target_include_directories(s10_control PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/include/utils"
  "${CMAKE_CURRENT_SOURCE_DIR}/interface/user_command")

# The entry needs the gain declaration, not the executable that publishes it.
# Build it alongside the three control objects. In a combined workspace the
# generated headers and the entry are already ordered by the workspace graph.
if(_s10_slots AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.18
   AND (CMAKE_GENERATOR STREQUAL "Unix Makefiles" OR
        (CMAKE_GENERATOR STREQUAL "Ninja" AND CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)))
  add_library(s10_entry OBJECT main.cpp)
  foreach(prop IN ITEMS COMPILE_DEFINITIONS COMPILE_OPTIONS INCLUDE_DIRECTORIES)
    set_property(TARGET s10_entry PROPERTY ${prop} "$<TARGET_PROPERTY:rl_deploy,${prop}>")
  endforeach()
  set(s10_entry_source "$<TARGET_OBJECTS:s10_entry>")
else()
  set(s10_entry_source main.cpp)
endif()

add_executable(rl_deploy
  "${s10_entry_source}"
  ${STATE_MACHINE_SRC}
  run_policy/s10_policy_gains.cpp
)

# The publisher fills the gain section after linking. Keep the externally visible
# definition out of the translation unit that reads it, even with global Unity.
set_source_files_properties(run_policy/s10_policy_gains.cpp PROPERTIES SKIP_UNITY_BUILD_INCLUSION ON)

if(CMAKE_GENERATOR STREQUAL "Unix Makefiles" AND NOT TARGET s10_entry)
  target_sources(rl_deploy PRIVATE ${s10_control_sources})
  set(s10_control_target rl_deploy)
else()
  target_link_libraries(rl_deploy s10_control)
  set(s10_control_target s10_control)
endif()

if(_s10_slots AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.18
   AND NOT DEFINED CMAKE_UNITY_BUILD)
  # Hardware, node setup and command feedback use the same ROS and Eigen headers.
  # Subscription registration stays independent of the feedback implementation.
  set_target_properties(${s10_control_target} PROPERTIES UNITY_BUILD ON UNITY_BUILD_MODE GROUP)
  set_source_files_properties(interface/robot/hardware/s10_hardware.cpp "${s10_parameters}"
    interface/dds_key_callback.cpp "${s10_connections}"
    PROPERTIES UNITY_GROUP control)

  # Instantiate the public ROS statistics factory once, alongside the sensors.
  # Keep the declaration private to these objects. Standalone source builds
  # and other rclcpp versions keep normal implicit instantiation.
  if(rclcpp_VERSION VERSION_GREATER_EQUAL 28 AND rclcpp_VERSION VERSION_LESS 29
     AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND s10_control_target STREQUAL "s10_control")
    target_sources(s10_control PRIVATE interface/metrics_factory.cpp)
    target_compile_options(s10_control PRIVATE
      "SHELL:-include \"${CMAKE_CURRENT_SOURCE_DIR}/interface/metrics_factory.hpp\"")
    set_source_files_properties(interface/robot/hardware/s10_sensors.cpp interface/metrics_factory.cpp
      PROPERTIES UNITY_GROUP sensors)
  endif()
endif()

add_library(onnxruntime SHARED IMPORTED)
set_target_properties(onnxruntime PROPERTIES IMPORTED_LOCATION "${THIRD_PARTY}/onnxruntime//${BUILD_PLATFORM}/lib/libonnxruntime.so")

ament_target_dependencies(rl_deploy
  rclcpp
  std_msgs
  drdds
)
if(BUILD_PLATFORM STREQUAL "arm")
  target_link_libraries(rl_deploy
    interface
    onnxruntime
    -lpthread
    -lm
    -lrt
    -ldl
    -lstdc++
  )
else()
  target_link_libraries(rl_deploy
    interface
    onnxruntime
    -lpthread
    -lm
    -lrt
    -ldl
    -lstdc++
  )
endif()


# Group similarly named input sections in the ARM executable. This reduces
# the compressed deployment size while retaining every input section.
if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.18 AND BUILD_PLATFORM STREQUAL "arm"
   AND CMAKE_SYSTEM_NAME STREQUAL "Linux" AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
  include(CheckLinkerFlag)
  check_linker_flag(CXX "LINKER:--sort-section=name" S10_LD_CAN_SORT_BY_NAME)
  if(S10_LD_CAN_SORT_BY_NAME)
    target_link_options(rl_deploy PRIVATE "LINKER:--sort-section=name")
  endif()
endif()

include(cmake/PolicyImage.cmake)

ament_package()
