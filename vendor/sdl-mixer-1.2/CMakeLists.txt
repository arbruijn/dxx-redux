cmake_minimum_required(VERSION 3.16)
project(SDL_mixer-1.2-cmake)

option(SDL_MIXER_STATIC "Build SDL_mixer as a static library" OFF)
if(SDL_MIXER_STATIC)
	set(SDL_MIXER_LIBTYPE STATIC)
else()
	set(SDL_MIXER_LIBTYPE SHARED)
endif()

add_library(SDL_mixer-1.2-cmake ${SDL_MIXER_LIBTYPE}
	dynamic_flac.c
	dynamic_fluidsynth.c 
	dynamic_mod.c
	dynamic_mp3.c
	dynamic_ogg.c
	effect_position.c
	effects_internal.c
	effect_stereoreverse.c
	load_aiff.c
	load_flac.c
	load_ogg.c
	load_voc.c
	mixer.c
	mp3utils.c
	music.c
	music_cmd.c
	music_flac.c
	music_fluidsynth.c
	music_mad.c
	music_mod.c
	music_modplug.c
	music_mpg.c
	music_ogg.c
	wavestream.c
	SDL_mixer.h
)

add_library(SDL_mixer-1.2-cmake::SDL_mixer-1.2-cmake ALIAS SDL_mixer-1.2-cmake)

find_package(SDL 1.2 REQUIRED)

find_package(PkgConfig REQUIRED) 
pkg_check_modules(OGG REQUIRED IMPORTED_TARGET ogg)
#pkg_check_modules(VORBIS REQUIRED IMPORTED_TARGET vorbis)
pkg_check_modules(VORBISFILE REQUIRED IMPORTED_TARGET vorbisfile)
pkg_check_modules(FLAC REQUIRED IMPORTED_TARGET flac)
pkg_check_modules(LIBMPG123 REQUIRED IMPORTED_TARGET libmpg123)
# MIDI playback (FluidSynth) is required, except on Windows where it is not
# used at all (a host FluidSynth must not leak into a cross build).
if(NOT WIN32)
	pkg_check_modules(FLUIDSYNTH REQUIRED IMPORTED_TARGET fluidsynth)
endif()
# The *_DYNAMIC macros (OGG_DYNAMIC, FLAC_DYNAMIC, MPG123_DYNAMIC,
# FLUIDSYNTH_DYNAMIC) are intentionally not defined: the codec libraries below
# are linked directly instead of being loaded with SDL_LoadObject().
target_compile_definitions(SDL_mixer-1.2-cmake PRIVATE
	WAV_MUSIC OGG_MUSIC MP3_MUSIC FLAC_MUSIC)
if(FLUIDSYNTH_FOUND)
	target_compile_definitions(SDL_mixer-1.2-cmake PRIVATE
		MID_MUSIC USE_FLUIDSYNTH_MIDI)
	target_link_libraries(SDL_mixer-1.2-cmake PUBLIC PkgConfig::FLUIDSYNTH)
endif()

target_include_directories(SDL_mixer-1.2-cmake PRIVATE ${SDL_INCLUDE_DIRS})
target_link_libraries(SDL_mixer-1.2-cmake PUBLIC
	SDL::SDL
	PkgConfig::OGG
	#PkgConfig::VORBIS
	PkgConfig::VORBISFILE
	PkgConfig::FLAC
	PkgConfig::LIBMPG123)

#target_include_directories(
#	SDL_mixer-1.2-cmake PUBLIC
#    "$<BUILD_INTERFACE:${PROJECT_SOURCE_DIR}>"
#    "$<INSTALL_INTERFACE:.>")
target_include_directories(SDL_mixer-1.2-cmake PUBLIC
	"${CMAKE_CURRENT_LIST_DIR}")
include(GNUInstallDirs)
install(
    TARGETS              SDL_mixer-1.2-cmake
    EXPORT               "${TARGETS_EXPORT_NAME}"
    LIBRARY DESTINATION  "${CMAKE_INSTALL_LIBDIR}"
    ARCHIVE DESTINATION  "${CMAKE_INSTALL_LIBDIR}"
    RUNTIME DESTINATION  "${CMAKE_INSTALL_BINDIR}"
    INCLUDES DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}")
install(
    FILES SDL_mixer.h
    DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}")
