# Native ELF data publication prototype. The GNU linker performs the full Release
# link once per code change. objcopy replaces two declared sections per gain edit.
if(NOT TARGET s10_publish_policy_image)
  include("${CMAKE_CURRENT_LIST_DIR}/PolicyPublisher.cmake")
endif()
target_compile_definitions(rl_deploy PRIVATE S10_PUBLISH_POLICY_GAINS)
# Keep rl_deploy a real executable target for downstream target_sources and
# target_link_libraries. Publish once after a link and refresh only the two
# data sections on a gain-only edit. The original build ID seeds each edit.
set(policy_note "${CMAKE_CURRENT_BINARY_DIR}/s10-template.note")
set(policy_image "${CMAKE_CURRENT_BINARY_DIR}/rl_deploy")
set(policy_gains "${CMAKE_CURRENT_SOURCE_DIR}/run_policy/policy.gains")
set(policy_stamp "${CMAKE_CURRENT_BINARY_DIR}/s10-gains.stamp")
add_custom_command(OUTPUT "${policy_stamp}"
  COMMAND s10_publish_policy_image "${CMAKE_OBJCOPY}" "${policy_image}" "${policy_note}"
    "${policy_gains}" "${policy_image}" --if-linked
  COMMAND "${CMAKE_COMMAND}" -E touch "${policy_stamp}"
  DEPENDS s10_publish_policy_image "${policy_gains}" VERBATIM)
add_custom_target(s10_refresh_gains DEPENDS "${policy_stamp}")
add_dependencies(rl_deploy s10_refresh_gains)
add_custom_command(TARGET rl_deploy POST_BUILD
  COMMAND "${CMAKE_OBJCOPY}" -O binary --only-section=.note.gnu.build-id
    "$<TARGET_FILE:rl_deploy>" "${policy_note}"
  COMMAND s10_publish_policy_image "${CMAKE_OBJCOPY}" "$<TARGET_FILE:rl_deploy>"
    "${policy_note}" "${policy_gains}" "$<TARGET_FILE:rl_deploy>"
  VERBATIM)
add_custom_target(s10_policy_image DEPENDS rl_deploy)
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
