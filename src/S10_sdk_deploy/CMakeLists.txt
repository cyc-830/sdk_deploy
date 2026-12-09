cmake_minimum_required(VERSION 3.10)

if(CMAKE_GENERATOR STREQUAL "Ninja")
  include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/s10-toolchain/S10BundledTools.cmake" OPTIONAL)
endif()
project(s10_sdk_deploy LANGUAGES CXX)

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

file(GLOB_RECURSE STATE_MACHINE_SRC "state_machine/*.c*")

add_executable(s10_policy_template
  main.cpp
  interface/robot/hardware/s10_hardware.cpp
  interface/robot/hardware/s10_sensors.cpp
  interface/dds_command.cpp
  ${STATE_MACHINE_SRC}
  run_policy/s10_policy_gains.cpp
)

option(S10_LIBSTDCXX_VARIANT_SWITCH "Use the GCC 13.3 switch for the 20 Jazzy callback forms" OFF)
if(S10_LIBSTDCXX_VARIANT_SWITCH)
  include("${CMAKE_CURRENT_SOURCE_DIR}/../../cmake/s10-toolchain/S10VariantDispatch.cmake")
  s10_use_variant_switch(s10_policy_template)
endif()

if(_s10_slots AND CMAKE_GENERATOR STREQUAL "Ninja" AND CMAKE_VERSION VERSION_GREATER_EQUAL 3.18
   AND NOT DEFINED CMAKE_UNITY_BUILD)
  # Compile the two command factories without the robot's Eigen state types.
  # The hardware and command consumers share those state types.
  target_compile_definitions(s10_policy_template PRIVATE S10_SEPARATE_COMMAND_ENDPOINTS)
  target_sources(s10_policy_template PRIVATE interface/dds_command_subscriptions.cpp)
  set_target_properties(s10_policy_template PROPERTIES UNITY_BUILD ON UNITY_BUILD_MODE GROUP)
  set_source_files_properties(interface/robot/hardware/s10_hardware.cpp interface/dds_command.cpp state_machine/parameters/s10_control_parameters.cpp
    PROPERTIES UNITY_GROUP control)
endif()
add_library(onnxruntime SHARED IMPORTED)
set_target_properties(onnxruntime PROPERTIES IMPORTED_LOCATION "${THIRD_PARTY}/onnxruntime//${BUILD_PLATFORM}/lib/libonnxruntime.so")

ament_target_dependencies(s10_policy_template
  rclcpp
  std_msgs
  drdds
)
if(BUILD_PLATFORM STREQUAL "arm")
  target_link_libraries(s10_policy_template
    interface
    onnxruntime
    -lpthread
    -lm
    -lrt
    -ldl
    -lstdc++
  )
else()
  target_link_libraries(s10_policy_template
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
    target_link_options(s10_policy_template PRIVATE "LINKER:--sort-section=name")
  endif()
endif()

include(cmake/PolicyImage.cmake)

ament_package()
