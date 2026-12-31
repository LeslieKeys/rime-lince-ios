cmake_minimum_required(VERSION 3.24)
project(direct_rime_ios LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(RIME_INCLUDE_DIR "" CACHE PATH "Path to librime headers (rime_api.h, rime_levers_api.h)")
if(NOT RIME_INCLUDE_DIR)
    message(FATAL_ERROR "Set -DRIME_INCLUDE_DIR=/path/to/rime/include")
endif()

file(STRINGS "${RIME_INCLUDE_DIR}/rime_api.h" rime_log_handler REGEX "^RIME_API void RimeSetLogHandler\\(")
if(rime_log_handler)
    add_compile_definitions(DIRECT_RIME_HAS_LOG_HANDLER=1)
endif()

enable_testing()
add_executable(engine-test
    engine.cpp
    engine-stroke.cpp
    engine-correction.cpp
    engine-audit.cpp
    stroke-filter.cpp
    engine_test.cpp
    stroke-filter-test.cpp
)
target_compile_definitions(engine-test PRIVATE INPUT_DIAGNOSTICS=0)
target_include_directories(engine-test PRIVATE "${RIME_INCLUDE_DIR}")
target_compile_options(engine-test PRIVATE -Wall -Wextra -Werror)

add_test(NAME engine-contract COMMAND engine-test)
add_test(NAME input-statistics-contract COMMAND engine-test --statistics)
add_test(NAME stroke-filter-contract COMMAND engine-test --stroke)
