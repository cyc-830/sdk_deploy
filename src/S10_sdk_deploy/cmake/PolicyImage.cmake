# Native ELF data publication prototype. The GNU linker performs the full Release
# link once per code change. objcopy replaces two declared sections per gain edit.
find_package(OpenSSL REQUIRED COMPONENTS Crypto)
add_executable(s10_publish_policy_image EXCLUDE_FROM_ALL run_policy/publish-gains.cpp)
target_link_libraries(s10_publish_policy_image PRIVATE OpenSSL::Crypto)
set_target_properties(s10_policy_template PROPERTIES OUTPUT_NAME "rl_deploy.template")
set(policy_note "${CMAKE_CURRENT_BINARY_DIR}/s10-template.note")
set(policy_image "${CMAKE_CURRENT_BINARY_DIR}/rl_deploy")
add_custom_command(OUTPUT "${policy_note}"
  COMMAND "${CMAKE_OBJCOPY}" -O binary --only-section=.note.gnu.build-id "$<TARGET_FILE:s10_policy_template>" "${policy_note}"
  DEPENDS s10_policy_template VERBATIM)
add_custom_command(OUTPUT "${policy_image}"
  COMMAND s10_publish_policy_image "${CMAKE_OBJCOPY}" "$<TARGET_FILE:s10_policy_template>"
    "${policy_note}" "${CMAKE_CURRENT_SOURCE_DIR}/run_policy/policy.gains" "${policy_image}"
  DEPENDS s10_publish_policy_image s10_policy_template "${policy_note}" run_policy/policy.gains VERBATIM)
add_custom_target(s10_policy_image ALL DEPENDS "${policy_image}")
# CMake 3.28 normally skips same-sized executables whose mtimes differ by
# less than a second. Scope the override to this generated program.
install(CODE [[
  set(_s10_had_install_always FALSE)
  if(DEFINED ENV{CMAKE_INSTALL_ALWAYS})
    set(_s10_had_install_always TRUE)
    set(_s10_save_install_always "$ENV{CMAKE_INSTALL_ALWAYS}")
  endif()
  set(ENV{CMAKE_INSTALL_ALWAYS} ON)
]])
install(PROGRAMS "${policy_image}" DESTINATION lib/${PROJECT_NAME})
install(CODE [[
  if(_s10_had_install_always)
    set(ENV{CMAKE_INSTALL_ALWAYS} "${_s10_save_install_always}")
  else()
    unset(ENV{CMAKE_INSTALL_ALWAYS})
  endif()
]])

# install(PROGRAMS) copies the published ELF but does not implement --strip.
# Use the configured target strip tool only when requested at install time.
string(CONFIGURE [[
  if(CMAKE_INSTALL_DO_STRIP)
    set(_s10_installed "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/@PROJECT_NAME@/rl_deploy")
    if(NOT IS_SYMLINK "${_s10_installed}")
      execute_process(COMMAND "@CMAKE_STRIP@" "${_s10_installed}" RESULT_VARIABLE _s10_strip_status)
      if(NOT _s10_strip_status STREQUAL "0")
        message(FATAL_ERROR "Could not strip ${_s10_installed} (${_s10_strip_status})")
      endif()
    endif()
  endif()
]] _s10_strip_install @ONLY)
install(CODE "${_s10_strip_install}")
