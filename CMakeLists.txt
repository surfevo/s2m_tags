cmake_minimum_required(VERSION 3.18)
project(s2m_tags NONE)

if (DEFINED ENV{SOURCE2MOD_SDK} AND NOT "$ENV{SOURCE2MOD_SDK}" STREQUAL "")
    file(TO_CMAKE_PATH "$ENV{SOURCE2MOD_SDK}" SOURCE2MOD_SDK)
else ()
    get_filename_component(SOURCE2MOD_SDK "${CMAKE_CURRENT_SOURCE_DIR}/../../vendor/source2mod-sdk" ABSOLUTE)
endif ()

include(${SOURCE2MOD_SDK}/SdkScripting.cmake)

set(SCRIPT_SOURCE "${CMAKE_CURRENT_SOURCE_DIR}/scripting/s2m_tags.sp")
set(SCRIPT_OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/s2m_tags.smx")

file(GLOB_RECURSE SCRIPT_DEPENDS
    "${SOURCE2MOD_SCRIPTING_INCLUDE}/*.inc"
    "${CMAKE_CURRENT_SOURCE_DIR}/scripting/include/*.inc"
)

add_custom_command(
    OUTPUT "${SCRIPT_OUTPUT}"
    COMMAND "${SOURCE2MOD_SPCOMP}"
        "${SCRIPT_SOURCE}"
        "-i${SOURCE2MOD_SCRIPTING_INCLUDE}"
        "-i${CMAKE_CURRENT_SOURCE_DIR}/scripting/include"
        "-o${SCRIPT_OUTPUT}"
    DEPENDS "${SCRIPT_SOURCE}" ${SCRIPT_DEPENDS}
    COMMENT "Compiling s2m_tags.sp -> s2m_tags.smx"
    VERBATIM
)

add_custom_target(s2m_tags ALL DEPENDS "${SCRIPT_OUTPUT}")
