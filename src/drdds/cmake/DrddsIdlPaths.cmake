# Jazzy's Linux IDL generators repeatedly normalize the same form of absolute
# dependency paths. Use CMake's native lexical operation for this input domain.
function(drdds_prepare_idl_paths restore_file)
  set(${restore_file} "" PARENT_SCOPE)
  set(rule "${ament_cmake_core_DIR}/core/normalize_path.cmake")
  if(CMAKE_CROSSCOMPILING OR NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux"
     OR CMAKE_VERSION VERSION_LESS 3.20 OR NOT EXISTS "${rule}"
     OR NOT "$ENV{ROS_DISTRO}" STREQUAL "jazzy")
    return()
  endif()
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${rule}")
  file(SHA256 "${rule}" digest)
  if(NOT digest STREQUAL "78fd33eccaad9dcbbbfed84c585b7dcba40cb6ccefd1cd82c20361cb83730a75")
    return()
  endif()
  # Keep ament's exact validation and normalization for all other inputs.
  # Evaluate the installed definition in this configure process only.
  file(READ "${rule}" original)
  set(fast [=[
    if(path MATCHES "^/[-A-Za-z0-9_./+]+$" AND NOT path MATCHES "//")
      cmake_path(NORMAL_PATH path OUTPUT_VARIABLE normalized)
      if(NOT normalized MATCHES "/$")
        set(${var} "${normalized}" PARENT_SCOPE)
        return()
      endif()
    endif()
]=])
  string(REPLACE "function(normalize_path var path)"
    "function(normalize_path var path)\n${fast}" specialized "${original}")
  cmake_language(EVAL CODE "${specialized}")
  set(${restore_file} "${rule}" PARENT_SCOPE)
endfunction()
