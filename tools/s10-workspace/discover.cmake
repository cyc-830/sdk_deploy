# This standalone probe runs only on native Jazzy ARM64. Script mode has
# no compiler from which to infer the platform. The consumer checks the ABI.
cmake_minimum_required(VERSION 3.28)
if(NOT CMAKE_VERSION MATCHES "^3[.]28[.]")
  return()
endif()
set(CMAKE_SHARED_LIBRARY_SUFFIX ".so")
set(CMAKE_SIZEOF_VOID_P 8)
set(CMAKE_LIBRARY_ARCHITECTURE aarch64-linux-gnu)
find_package(Python3 QUIET MODULE COMPONENTS Interpreter Development)
if(NOT Python3_FOUND)
  return()
endif()

# Pass plain data, never generated setup code, to the same CMake version.
set(data "")
foreach(field IN ITEMS EXECUTABLE INTERPRETER_SIGNATURE INTERPRETER_PROPERTIES
      INCLUDE_DIR LIBRARY_RELEASE DEVELOPMENT_MODULE_SIGNATURE DEVELOPMENT_EMBED_SIGNATURE)
  string(APPEND data "_Python3_${field}=${_Python3_${field}}\n")
endforeach()
file(WRITE "${dest}.tmp" "${data}")
file(RENAME "${dest}.tmp" "${dest}")

# Run the installed ament converter on the same two source manifests.
set(converter "/opt/ros/jazzy/share/ament_cmake_core/cmake/core/package_xml_2_cmake.py")
if(EXISTS "${converter}")
  foreach(pkg IN ITEMS drdds S10_sdk_deploy)
    get_filename_component(xml "${CMAKE_CURRENT_LIST_DIR}/../../src/${pkg}/package.xml" ABSOLUTE)
    file(SHA256 "${xml}" checksum)
    execute_process(COMMAND "${Python3_EXECUTABLE}" "${converter}" "${xml}" "${dest}.${pkg}.tmp" RESULT_VARIABLE rc)
    if(rc EQUAL 0)
      file(RENAME "${dest}.${pkg}.tmp" "${dest}.${pkg}.${checksum}.cmake")
    endif()
  endforeach()
endif()
