# Vendored libraries are linked statically.
# Shared by d1/ and d2/: builds the vendored SDL 1.2 pieces when requested.
# Include after the options are declared and before any find_package(SDL).
set(DXX_VENDOR_DIR "${CMAKE_CURRENT_LIST_DIR}")

# Libraries built by vendor/fetch-deps.sh --build (SDL2, ogg, vorbisfile, flac,
# mpg123, fluidsynth, physfs, zlib, libpng, glew) are used in preference to the system ones when present.
set(DXX_VENDOR_DEPS_PREFIX "${DXX_VENDOR_DIR}/deps/install")
if(CMAKE_CROSSCOMPILING AND CMAKE_C_COMPILER)
    # fetch-deps.sh installs cross builds into install-<compiler triplet>
    get_filename_component(_dxx_cc "${CMAKE_C_COMPILER}" NAME)
    string(REGEX REPLACE "(-gcc|-cc|-clang)(\\.exe)?$" "" _dxx_triplet "${_dxx_cc}")
    set(DXX_VENDOR_DEPS_PREFIX "${DXX_VENDOR_DIR}/deps/install-${_dxx_triplet}")
endif()
if(IS_DIRECTORY "${DXX_VENDOR_DEPS_PREFIX}")
    message(STATUS "Using libraries from ${DXX_VENDOR_DEPS_PREFIX}")
    list(PREPEND CMAKE_PREFIX_PATH "${DXX_VENDOR_DEPS_PREFIX}")
    if(DEFINED ENV{PKG_CONFIG_PATH} AND NOT "$ENV{PKG_CONFIG_PATH}" STREQUAL "")
        set(ENV{PKG_CONFIG_PATH} "${DXX_VENDOR_DEPS_PREFIX}/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
    else()
        set(ENV{PKG_CONFIG_PATH} "${DXX_VENDOR_DEPS_PREFIX}/lib/pkgconfig")
    endif()
    # sdl12-compat dlopen()s SDL2 at runtime, so the directory must be in the RPATH.
    list(APPEND CMAKE_BUILD_RPATH "${DXX_VENDOR_DEPS_PREFIX}/lib")
endif()

if(VENDORED_SDL12_COMPAT)
    set(SDL12_STATIC ON CACHE BOOL "" FORCE)
    set(SDL12DEVEL OFF CACHE BOOL "" FORCE)
    set(STATICDEVEL OFF CACHE BOOL "" FORCE)
    add_subdirectory("${DXX_VENDOR_DIR}/sdl12-compat" "${CMAKE_BINARY_DIR}/vendor/sdl12-compat")
    list(PREPEND CMAKE_MODULE_PATH "${DXX_VENDOR_DIR}/cmake")
endif()

if(SDLMIXER)
    set(SDL_MIXER_STATIC ON CACHE BOOL "" FORCE)
    add_subdirectory("${DXX_VENDOR_DIR}/SDL_Mixer-1.2-cmake" "${CMAKE_BINARY_DIR}/vendor/SDL_Mixer-1.2-cmake")
    set(SDL_MIXER_LIBRARY SDL_mixer-1.2-cmake)
endif()
