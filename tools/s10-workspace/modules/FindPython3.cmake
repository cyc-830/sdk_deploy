# ROSIDL asks for the same interpreter for every backend in this configure.
# Reuse only an already resolved, identical unversioned request. NumPy,
# development headers and other requests still go through CMake.
if(Python3_FIND_COMPONENTS STREQUAL "Interpreter" AND NOT Python3_FIND_VERSION
   AND Python3_Interpreter_FOUND AND TARGET Python3::Interpreter
   AND EXISTS "${Python3_EXECUTABLE}")
  get_target_property(_s10_interpreter Python3::Interpreter IMPORTED_LOCATION)
  if(_s10_interpreter STREQUAL Python3_EXECUTABLE)
    unset(_s10_interpreter)
    set(Python3_FOUND TRUE)
    return()
  endif()
  unset(_s10_interpreter)
endif()
include("${CMAKE_ROOT}/Modules/FindPython3.cmake")
