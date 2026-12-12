# Vendored libraries are linked statically.
# Shared by d1/ and d2/: builds the vendored SDL 1.2 pieces when requested.
# Include after the options are declared and before any find_package(SDL).
set(DXX_VENDOR_DIR "${CMAKE_CURRENT_LIST_DIR}")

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
