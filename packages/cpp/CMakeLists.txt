cmake_minimum_required(VERSION 3.20)
project(isthatanai_cpp VERSION 1.0.0 LANGUAGES C CXX)

# Estándar: C++20 para la librería, C11 para el consumidor externo.
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

set(ISTHATANAI_SOURCES
  src/isthatanai.cpp
  src/capi.cpp
)

# Cabeceras públicas: la API C++ propia y la ABI C común de spec/include.
set(ISTHATANAI_PUBLIC_INCLUDES
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
  "${CMAKE_CURRENT_SOURCE_DIR}/../../spec/include"
)

# Librería estática: isthatanai_static.lib (MSVC/clang) o libisthatanai_static.a.
add_library(isthatanai_static STATIC ${ISTHATANAI_SOURCES})
target_include_directories(isthatanai_static PUBLIC ${ISTHATANAI_PUBLIC_INCLUDES})
set_target_properties(isthatanai_static PROPERTIES
  OUTPUT_NAME isthatanai_static
  POSITION_INDEPENDENT_CODE ON
)

# Librería compartida: isthatanai.dll + isthatanai.lib (Windows) o
# libisthatanai.so (Linux) / libisthatanai.dylib (macOS).
add_library(isthatanai_shared SHARED ${ISTHATANAI_SOURCES})
target_include_directories(isthatanai_shared PUBLIC ${ISTHATANAI_PUBLIC_INCLUDES})
set_target_properties(isthatanai_shared PROPERTIES
  OUTPUT_NAME isthatanai
  POSITION_INDEPENDENT_CODE ON
)
if(WIN32)
  set_target_properties(isthatanai_shared PROPERTIES
    WINDOWS_EXPORT_ALL_SYMBOLS ON
  )
endif()

if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
  target_compile_options(isthatanai_static PRIVATE -Wall -Wextra)
  target_compile_options(isthatanai_shared PRIVATE -Wall -Wextra)
endif()

enable_testing()

# Test de conformidad C++ (vectores fijos, seguridad y contadores).
add_executable(isthatanai_conformance test/conformance.cpp)
target_link_libraries(isthatanai_conformance PRIVATE isthatanai_static)
set_target_properties(isthatanai_conformance PROPERTIES OUTPUT_NAME conformance)
add_test(NAME conformance COMMAND isthatanai_conformance)

# Test C++ de la ABI C (dos instancias independientes y rechazos seguros).
add_executable(isthatanai_capi_test test/capi_test.cpp)
target_link_libraries(isthatanai_capi_test PRIVATE isthatanai_static)
set_target_properties(isthatanai_capi_test PROPERTIES OUTPUT_NAME capi_test)
add_test(NAME capi_test COMMAND isthatanai_capi_test)

# Consumidor externo en C puro enlazado con la librería estática.
add_executable(isthatanai_consumer test/consumer.c)
target_include_directories(isthatanai_consumer PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../../spec/include"
)
target_link_libraries(isthatanai_consumer PRIVATE isthatanai_static)
# El enlazador debe ser C++ porque la librería estática usa la biblioteca
# estándar de C++; el archivo consumer.c se compila como C.
set_target_properties(isthatanai_consumer PROPERTIES
  LINKER_LANGUAGE CXX
  OUTPUT_NAME consumer
)
add_test(NAME consumer COMMAND isthatanai_consumer)

if(CMAKE_C_COMPILER_ID MATCHES "Clang|GNU")
  target_compile_options(isthatanai_consumer PRIVATE -Wall -Wextra)
endif()
if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
  target_compile_options(isthatanai_conformance PRIVATE -Wall -Wextra)
  target_compile_options(isthatanai_capi_test PRIVATE -Wall -Wextra)
endif()
