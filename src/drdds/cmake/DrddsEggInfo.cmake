# Included in the verified Jazzy rosidl extension, in the scope that owns the
# list of generated package modules. Keep ament's installer and setup command.
macro(drdds_install_generated_package)
  set(_recipe "${ament_cmake_python_DIR}/ament_python_install_package.cmake")
  set(_hash "")
  if(EXISTS "${_recipe}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_recipe}")
    file(SHA256 "${_recipe}" _hash)
  endif()
  if(NOT _hash STREQUAL "9bb47996fbbcd42dcb64a086a88ec6a91f800cb1c1c73c6dbc56e9f95ef2e0c6"
     OR AMENT_CMAKE_SYMLINK_INSTALL OR NOT CMAKE_GENERATOR STREQUAL "Ninja"
     OR NOT EXISTS "/var/lib/dpkg/status" OR EXISTS "${CMAKE_CURRENT_LIST_DIR}/setup.cfg")
    ament_python_install_package(${ARGV})
  else()
    file(READ "${_recipe}" _rules)
    string(REPLACE "ament_python_install_package)" "drdds_ament_install_package)" _rules "${_rules}")
    string(REPLACE "_ament_cmake_python_install_package(" "_drdds_ament_install(" _rules "${_rules}")
    string(REPLACE "function(_ament_cmake_python_install_package " "function(_drdds_ament_install " _rules "${_rules}")
    set(_egg_files "")
    set(_base "${CMAKE_CURRENT_BINARY_DIR}/ament_cmake_python/${PROJECT_NAME}")
    foreach(_file IN ITEMS PKG-INFO SOURCES.txt dependency_links.txt top_level.txt)
      list(APPEND _egg_files "${_base}/${PROJECT_NAME}.egg-info/${_file}")
    endforeach()
    set(_manifest "${CMAKE_CURRENT_BINARY_DIR}/drdds_binding_rule/package-modules")
    list(JOIN _generated_py_files "\n" _names)
    file(GENERATE OUTPUT "${_manifest}" CONTENT "${_output_path}/__init__.py\n${_names}\n")
    set(_stage "${_base}/egg-sources")
    set(_stager "${CMAKE_CURRENT_SOURCE_DIR}/cmake/DrddsStageModules.cmake")
    file(MAKE_DIRECTORY "${_stage}")
    # Keep dpkg changes as an input without relying on the board's wall clock.
    set(_dpkg_state "/var/lib/dpkg/status")
    if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.18)
      set(_dpkg_state "${CMAKE_CURRENT_BINARY_DIR}/drdds_binding_rule/dpkg-state")
      add_custom_target(drdds_check_package_state
        BYPRODUCTS "${_dpkg_state}"
        COMMAND "${CMAKE_COMMAND}" "-Ddatabase=/var/lib/dpkg/status" "-Dstamp=${_dpkg_state}"
          -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/DrddsPackageState.cmake"
        VERBATIM)
    endif()
    string(REPLACE [=[COMMAND ${python_interpreter} setup.py egg_info
    WORKING_DIRECTORY "${build_dir}"]=] [=[COMMAND ${CMAKE_COMMAND}
      "-Dmanifest=${_manifest}" "-Dstage=${_stage}" "-Dpackage_name=${package_name}"
      "-Dpackage_dir=${_output_path}" "-Dsetup=${build_dir}/setup.py" -P "${_stager}"
    COMMAND ${python_interpreter} setup.py egg_info
    COMMAND ${CMAKE_COMMAND} -E copy_directory "${_stage}/${package_name}.egg-info" "${build_dir}/${package_name}.egg-info"
    WORKING_DIRECTORY "${_stage}"]=] _rules "${_rules}")
    string(REPLACE [=[add_custom_target(
    ament_cmake_python_build_${package_name}_egg ALL]=]
      [=[add_custom_command(OUTPUT ${_egg_files}]=] _rules "${_rules}")
    string(REPLACE [=[DEPENDS ${egg_dependencies}
  )]=] [=[DEPENDS ${egg_dependencies} ${_generated_py_files} "${_output_path}/__init__.py"
      "${_manifest}" "${_stager}" "${build_dir}/setup.py" "${python_interpreter}" "${_recipe}"
      "${_dpkg_state}"
    VERBATIM)
  add_custom_target(ament_cmake_python_build_${package_name}_egg ALL DEPENDS ${_egg_files})]=]
      _rules "${_rules}")
    set(_local "${CMAKE_CURRENT_BINARY_DIR}/drdds_binding_rule/ament-package.cmake")
    file(WRITE "${_local}" "${_rules}")
    include("${_local}")
    if(_drdds_binding_hook AND TARGET Python3::Interpreter)
      # This verified extension calls ament with its default destination.
      # Record the same interpreter and path for both installation schedules.
      drdds_ament_install_package(${ARGV} SKIP_COMPILE)
      get_executable_path(_drdds_python Python3::Interpreter CONFIGURE)
      set(_drdds_binding_site "${CMAKE_INSTALL_PREFIX}/${PYTHON_INSTALL_DIR}/${ARGV0}")
      set_property(DIRECTORY PROPERTY DRDDS_INSTALL_INTERPRETER "${_drdds_python}")
      set_property(DIRECTORY PROPERTY DRDDS_INSTALL_SITE "${_drdds_binding_site}")
      install(CODE "if(NOT _drdds_supervised)
        execute_process(COMMAND \"${_drdds_python}\" -m compileall \"${_drdds_binding_site}\")
      endif()")
    else()
      drdds_ament_install_package(${ARGV})
    endif()
  endif()
endmacro()
