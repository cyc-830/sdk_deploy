# Opt-in CMAKE_PROJECT_INCLUDE for the ARM S10 executable on ROS 2 Jazzy.
if(NOT PROJECT_NAME STREQUAL "s10_sdk_deploy" OR NOT BUILD_PLATFORM STREQUAL "arm")
  return()
endif()

function(s10_use_application_lld)
  if(TARGET s10_policy_template)
    set(app s10_policy_template)
  else()
    set(app rl_deploy)
  endif()
  if(S10_LIBSTDCXX_VARIANT_SWITCH)
    include("${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../s10-toolchain/S10VariantDispatch.cmake")
    s10_use_variant_switch(${app})
  endif()
  find_program(S10_LLD NAMES ld.lld HINTS "$ENV{S10_LLD_BIN_DIR}" REQUIRED)
  get_filename_component(linker_bin "${S10_LLD}" DIRECTORY)
  set(boundaries "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/exports.ld")
  set(sections "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/sections.ld")
  target_link_options(${app} PRIVATE
    "-B${linker_bin}/" "-fuse-ld=lld"
    "LINKER:--threads=1,--build-id=sha1,-T,${boundaries}"
    "LINKER:-T,${sections}")
  set_property(TARGET ${app} APPEND PROPERTY LINK_DEPENDS "${boundaries}" "${sections}")
endfunction()

cmake_language(DEFER CALL s10_use_application_lld)
