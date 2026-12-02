# Build the independent archive with the same S10 CMake project. Ninja in
# the child tree owns its source/header dependencies on subsequent builds.
set(_gamepad_archive "${S10_EARLY_GAMEPAD_DIR}/interface/libinterface.a")
set(_publisher "${S10_EARLY_GAMEPAD_DIR}/s10_publish_policy_image")
set(_gamepad_args "-DCMAKE_MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM}")
foreach(var IN ITEMS CMAKE_CXX_COMPILER CMAKE_CXX_COMPILER_LAUNCHER CMAKE_TOOLCHAIN_FILE
    CMAKE_BUILD_TYPE CMAKE_CXX_FLAGS CMAKE_CXX_FLAGS_RELEASE CMAKE_CXX_FLAGS_RELWITHDEBINFO
    CMAKE_CXX_FLAGS_DEBUG CMAKE_CXX_FLAGS_MINSIZEREL CMAKE_POSITION_INDEPENDENT_CODE
    CMAKE_CXX_EXTENSIONS CMAKE_AR CMAKE_RANLIB CMAKE_SYSROOT CMAKE_UNITY_BUILD
    CMAKE_PROJECT_INCLUDE S10_CC1PLUS_JEMALLOC)
  if(DEFINED ${var})
    # S10IsolatedCores adds its own launchers in the child project.
    if(var STREQUAL "CMAKE_CXX_COMPILER_LAUNCHER")
      get_property(_user_launcher CACHE "${var}" PROPERTY VALUE)
      set(_value "${_user_launcher}")
    else()
      set(_value "${${var}}")
    endif()
    string(REPLACE ";" "\\;" _value "${_value}")
    list(APPEND _gamepad_args "-D${var}=${_value}")
  endif()
endforeach()
add_custom_target(s10_build_gamepad
  COMMAND bash "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/s10-parallel/gamepad.bash"
    "${CMAKE_CURRENT_SOURCE_DIR}" "${S10_EARLY_GAMEPAD_DIR}" ${_gamepad_args}
  BYPRODUCTS "${_gamepad_archive}" "${_publisher}"
  VERBATIM)
add_library(interface STATIC IMPORTED)
set_target_properties(interface PROPERTIES IMPORTED_LOCATION "${_gamepad_archive}"
  INTERFACE_LINK_LIBRARIES "-lpthread;-lm;-lrt;-ldl;-lstdc++")
add_dependencies(interface s10_build_gamepad)
add_executable(s10_publish_policy_image IMPORTED)
set_target_properties(s10_publish_policy_image PROPERTIES IMPORTED_LOCATION "${_publisher}")
add_dependencies(s10_publish_policy_image s10_build_gamepad)
