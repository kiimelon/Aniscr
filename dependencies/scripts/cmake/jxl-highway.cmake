# Aniscr external Highway integration.
# Load the existing static Highway package globally.

get_filename_component(
    ANISCR_DEPS
    "${CMAKE_CURRENT_LIST_DIR}/../.."
    ABSOLUTE
)

set(ANISCR_PREFIX "${ANISCR_DEPS}/output")

if(NOT TARGET hwy::hwy AND NOT TARGET hwy)

    find_package(
        hwy 1.0.7
        CONFIG REQUIRED GLOBAL
        PATHS "${ANISCR_PREFIX}/lib/cmake/hwy"
        NO_DEFAULT_PATH
        NO_CMAKE_FIND_ROOT_PATH
    )

endif()

if(TARGET hwy::hwy)
    set(ANISCR_HWY_TARGET hwy::hwy)
elseif(TARGET hwy)
    set(ANISCR_HWY_TARGET hwy)
else()
    message(FATAL_ERROR
        "Aniscr: Highway package exported no supported target")
endif()

get_target_property(
    ANISCR_HWY_TYPE
    ${ANISCR_HWY_TARGET}
    TYPE
)

if(NOT ANISCR_HWY_TYPE STREQUAL "STATIC_LIBRARY")
    message(FATAL_ERROR
        "Aniscr: Highway target is not static")
endif()

get_target_property(
    ANISCR_HWY_LOCATION
    ${ANISCR_HWY_TARGET}
    IMPORTED_LOCATION_RELEASE
)

if(NOT ANISCR_HWY_LOCATION)
    get_target_property(
        ANISCR_HWY_LOCATION
        ${ANISCR_HWY_TARGET}
        IMPORTED_LOCATION
    )
endif()

if(NOT ANISCR_HWY_LOCATION STREQUAL
    "${ANISCR_PREFIX}/lib/libhwy.a")
    message(FATAL_ERROR
        "Aniscr: Unexpected Highway archive: ${ANISCR_HWY_LOCATION}")
endif()

message(STATUS
    "Aniscr Highway target: ${ANISCR_HWY_TARGET}")

message(STATUS
    "Aniscr Highway archive: ${ANISCR_HWY_LOCATION}")

message(STATUS
    "Aniscr Highway static integration: PASS")
