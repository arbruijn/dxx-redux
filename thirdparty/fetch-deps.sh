#!/usr/bin/env bash
# Download (and optionally build) known-good releases of SDL2, libogg,
# libvorbis (vorbisfile), FLAC, mpg123, FluidSynth, PhysFS, zlib, libpng and GLEW into
# thirdparty/deps.
#
#   thirdparty/fetch-deps.sh            download + unpack sources only
#   thirdparty/fetch-deps.sh --build    download, then build and install everything
#   thirdparty/fetch-deps.sh --clean    delete the install dir (thirdparty/deps/install) and all
#                                   build products, keeping the downloaded and unpacked
#                                   sources, and exit; with --build, clean first and
#                                   then rebuild
#   thirdparty/fetch-deps.sh --latest   use the newest upstream releases instead of
#                                   the pinned versions below (combine with --build)
#
# Sources go to   thirdparty/deps/src/
# Install prefix  thirdparty/deps/install/   (override: DEPS_PREFIX=/some/dir)
#                 thirdparty/deps/install-<triplet>/ when cross compiling
#
# When thirdparty/deps/install exists, thirdparty/thirdparty.cmake adds it to
# CMAKE_PREFIX_PATH / PKG_CONFIG_PATH / the build RPATH, so the d1/ and d2/
# CMake builds pick the libraries up automatically (remove the directory to
# go back to the system libraries).
#
# Versions are pinned in this script (the latest releases at the time of
# writing). Override one with e.g. SDL2_VERSION=2.30.0 (also LIBOGG_VERSION,
# LIBVORBIS_VERSION, FLAC_VERSION, MPG123_VERSION, FLUIDSYNTH_VERSION,
# PHYSFS_VERSION, ZLIB_VERSION, LIBPNG_VERSION, GLEW_VERSION); an override wins over --latest.
#
# Cross compiling: export CMAKE_TOOLCHAIN_FILE=/path/to/toolchain.cmake. The
# install dir is added to the toolchain's CMAKE_FIND_ROOT_PATH so the libraries
# can find each other. Use a separate DEPS_PREFIX / DEPS_DIR for
# cross builds so they don't mix with native ones. FluidSynth also needs a
# cross-built glib, which this script doesn't provide; it is skipped
# automatically when the toolchain targets Windows.
#
# Build requirements: curl, tar (xz, bz2), cmake, make or ninja, a C/C++
# compiler and pkg-config. FluidSynth additionally needs the glib-2.0
# development files from the system (libglib2.0-dev).

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
deps=${DEPS_DIR:-$here/deps}
src=$deps/src
jobs=${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)}
build=0
latest=0
clean=0

# Pinned versions.
PINNED_SDL2=2.32.10
PINNED_LIBOGG=1.3.6
PINNED_LIBVORBIS=1.3.7
PINNED_FLAC=1.5.0
PINNED_MPG123=1.34.1
PINNED_FLUIDSYNTH=2.6.3
PINNED_PHYSFS=3.2.0
PINNED_ZLIB=1.3.2
PINNED_LIBPNG=1.6.59
PINNED_GLEW=2.3.1

usage() { sed -n '2,37p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

for arg in "$@"; do
    case $arg in
        --build) build=1 ;;
        --latest) latest=1 ;;
        --clean) clean=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown argument: $arg" >&2; usage >&2; exit 1 ;;
    esac
done

log() { printf '\n==> %s\n' "$*"; }
die() { echo "error: $*" >&2; exit 1; }

command -v curl >/dev/null || die "curl is required"
command -v tar >/dev/null || die "tar is required"

target_system=
# Cross compiling: wrap the toolchain file so the install prefix is searched
# (toolchains usually restrict find_*() to CMAKE_FIND_ROOT_PATH).
tc=()
if [ -n "${CMAKE_TOOLCHAIN_FILE:-}" ]; then
    command -v cmake >/dev/null || die "cmake is required for cross compiling"
    mkdir -p "$deps"
    printf 'include("%s")\nmessage("SYSTEM=${CMAKE_SYSTEM_NAME}")\nmessage("CC=${CMAKE_C_COMPILER}")\n' "$CMAKE_TOOLCHAIN_FILE" > "$deps/print-cc.cmake"
    out=$(cmake -P "$deps/print-cc.cmake" 2>&1 || true)
    target_system=$(printf '%s\n' "$out" | sed -n 's/^SYSTEM=//p' | tail -n1)
    cc=$(printf '%s\n' "$out" | sed -n 's/^CC=//p' | tail -n1)
    host=$(basename "$cc" | sed 's/-\(gcc\|cc\|clang\)$//')
    prefix=${DEPS_PREFIX:-$deps/install-$host}
    bsuf=-$host
    wrapper=$deps/toolchain-wrapper.cmake
    printf 'include("%s")\nlist(APPEND CMAKE_FIND_ROOT_PATH "%s")\n' \
        "$CMAKE_TOOLCHAIN_FILE" "$prefix" > "$wrapper"
    tc=(-DCMAKE_TOOLCHAIN_FILE="$wrapper")
    log "cross compiling for $host ($target_system) (toolchain $CMAKE_TOOLCHAIN_FILE)"
else
    prefix=${DEPS_PREFIX:-$deps/install}
    bsuf=
    host=
fi

if [ $clean -eq 1 ]; then
    case $prefix in
        ""|/|"$HOME"|"$HOME"/) die "refusing to remove install dir '$prefix'" ;;
    esac
    if [ -e "$prefix" ]; then
        log "removing $prefix"
        rm -rf -- "$prefix"
    else
        echo "$prefix does not exist"
    fi
    for d in "$src"/*/dxx-build*; do
        [ -d "$d" ] || continue
        log "removing $d"
        rm -rf -- "$d"
    done
    [ $build -eq 1 ] || exit 0
fi

fetch() { curl -fsSL --retry 3 "$@"; }

# latest_from_index URL PREFIX SUFFIX: highest PREFIX<version>SUFFIX in a
# directory listing.
latest_from_index() {
    local url=$1 pre=$2 suf=$3 v
    v=$(fetch "$url" | grep -o "$pre[0-9][0-9.]*[0-9]$suf" | sed "s/^$pre//; s/$suf\$//" | sort -uV | tail -n1)
    [ -n "$v" ] || die "could not determine latest version from $url"
    echo "$v"
}

# latest_github_tag OWNER/REPO TAG_REGEX [releases|tags]: highest matching tag.
latest_github_tag() {
    local t key=tag_name
    [ "${3:-releases}" = tags ] && key=name
    t=$(fetch "https://api.github.com/repos/$1/${3:-releases}?per_page=100" |
        grep -o "\"$key\": *\"[^\"]*\"" | sed 's/.*: *"//; s/"$//' |
        grep -E "$2" | sort -V | tail -n1)
    [ -n "$t" ] || die "could not determine latest release of $1"
    echo "$t"
}

# download NAME URL: fetch URL and unpack into $src/NAME (top dir stripped).
download() {
    local name=$1 url=$2 file
    file=$src/.dl-$name.tar
    if [ -e "$src/$name/.unpacked" ] && [ "$(cat "$src/$name/.unpacked")" = "$url" ]; then
        echo "$name: already unpacked ($url)"
        return
    fi
    log "$name: $url"
    mkdir -p "$src"
    fetch -o "$file" "$url"
    rm -rf "${src:?}/$name"
    mkdir -p "$src/$name"
    tar -xf "$file" -C "$src/$name" --strip-components=1
    rm -f "$file"
    echo "$url" > "$src/$name/.unpacked"
}

want_fluid=1
[ "$target_system" = Windows ] && want_fluid=0

# --- resolve versions and download -------------------------------------------

# resolve VAR OVERRIDE PINNED LATEST_CMD...: explicit override, else the
# newest upstream release with --latest, else the pinned version.
resolve() {
    local var=$1 override=$2 pinned=$3; shift 3
    if [ -n "$override" ]; then printf -v "$var" %s "$override"
    elif [ $latest -eq 1 ]; then printf -v "$var" %s "$("$@")"
    else printf -v "$var" %s "$pinned"; fi
}

sdl_latest() { local t; t=$(latest_github_tag libsdl-org/SDL '^release-2\.[0-9]+\.[0-9]+$'); echo "${t#release-}"; }
fluid_latest() { local t; t=$(latest_github_tag FluidSynth/fluidsynth '^v[0-9]+\.[0-9]+\.[0-9]+$'); echo "${t#v}"; }
physfs_latest() { local t; t=$(latest_github_tag icculus/physfs '^release-[0-9]+\.[0-9]+\.[0-9]+$'); echo "${t#release-}"; }
zlib_latest() { local t; t=$(latest_github_tag madler/zlib '^v[0-9]+\.[0-9]+(\.[0-9]+)*$'); echo "${t#v}"; }
png_latest() { local t; t=$(latest_github_tag pnggroup/libpng '^v1\.[0-9]+\.[0-9]+$' tags); echo "${t#v}"; }
glew_latest() { local t; t=$(latest_github_tag nigels-com/glew '^glew-[0-9]+\.[0-9]+\.[0-9]+$'); echo "${t#glew-}"; }

resolve sdl2 "${SDL2_VERSION:-}" $PINNED_SDL2 sdl_latest
resolve ogg "${LIBOGG_VERSION:-}" $PINNED_LIBOGG latest_from_index https://downloads.xiph.org/releases/ogg/ libogg- .tar.xz
resolve vorbis "${LIBVORBIS_VERSION:-}" $PINNED_LIBVORBIS latest_from_index https://downloads.xiph.org/releases/vorbis/ libvorbis- .tar.xz
resolve flac "${FLAC_VERSION:-}" $PINNED_FLAC latest_from_index https://downloads.xiph.org/releases/flac/ flac- .tar.xz
resolve mpg123 "${MPG123_VERSION:-}" $PINNED_MPG123 latest_from_index https://mpg123.de/download/ mpg123- .tar.bz2
resolve fluid "${FLUIDSYNTH_VERSION:-}" $PINNED_FLUIDSYNTH fluid_latest
resolve physfs "${PHYSFS_VERSION:-}" $PINNED_PHYSFS physfs_latest
resolve zlib "${ZLIB_VERSION:-}" $PINNED_ZLIB zlib_latest
resolve png "${LIBPNG_VERSION:-}" $PINNED_LIBPNG png_latest
resolve glew "${GLEW_VERSION:-}" $PINNED_GLEW glew_latest

echo "SDL2 $sdl2, libogg $ogg, libvorbis $vorbis, FLAC $flac, mpg123 $mpg123, FluidSynth $fluid, PhysFS $physfs, zlib $zlib, libpng $png, GLEW $glew"
[ $want_fluid -eq 1 ] || echo "(FluidSynth is skipped for Windows targets)"

download sdl2 "https://github.com/libsdl-org/SDL/releases/download/release-$sdl2/SDL2-$sdl2.tar.gz"
download libogg "https://downloads.xiph.org/releases/ogg/libogg-$ogg.tar.xz"
download libvorbis "https://downloads.xiph.org/releases/vorbis/libvorbis-$vorbis.tar.xz"
download flac "https://downloads.xiph.org/releases/flac/flac-$flac.tar.xz"
download mpg123 "https://mpg123.de/download/mpg123-$mpg123.tar.bz2"
[ $want_fluid -eq 0 ] || download fluidsynth "https://github.com/FluidSynth/fluidsynth/archive/refs/tags/v$fluid.tar.gz"
download physfs "https://github.com/icculus/physfs/archive/refs/tags/release-$physfs.tar.gz"
download zlib "https://github.com/madler/zlib/releases/download/v$zlib/zlib-$zlib.tar.xz"
download libpng "https://github.com/pnggroup/libpng/archive/refs/tags/v$png.tar.gz"
download glew "https://github.com/nigels-com/glew/releases/download/glew-$glew/glew-$glew.tgz"

if [ $build -eq 0 ]; then
    echo
    echo "Sources unpacked in $src. Re-run with --build to build and install them."
    exit 0
fi

# --- build -------------------------------------------------------------------

command -v cmake >/dev/null || die "cmake is required for --build"
command -v pkg-config >/dev/null || die "pkg-config is required for --build"

mkdir -p "$prefix"
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export CMAKE_PREFIX_PATH="$prefix${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
gen=()
command -v ninja >/dev/null && gen=(-G Ninja)


# cmake_build NAME [cmake args...]
cmake_build() {
    local name=$1; shift
    log "building $name"
    cmake -S "$src/$name/${SRC_SUBDIR:-.}" -B "$src/$name/dxx-build$bsuf" "${gen[@]}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$prefix" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_PREFIX_PATH="$prefix" \
        -DCMAKE_INSTALL_RPATH="$prefix/lib" \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED_LIBS=ON \
        ${tc[@]+"${tc[@]}"} \
        "$@"
    cmake --build "$src/$name/dxx-build$bsuf" --parallel "$jobs"
    cmake --install "$src/$name/dxx-build$bsuf"
}

sdl_opts=""
if [ "$host" = "i586-w64-mingw32" ]; then
    sdl_opts="-DSDL_SSE=OFF -DSDL_SSE2=OFF -DSDL_SSE3=OFF"
fi
cmake_build sdl2 -DSDL_TEST=OFF -DSDL_TESTS=OFF $sdl_opts
cmake_build zlib -DZLIB_BUILD_TESTING=OFF -DZLIB_BUILD_STATIC=OFF -DZLIB_BUILD_SHARED=ON
cmake_build libpng -DPNG_SHARED=ON -DPNG_STATIC=OFF -DPNG_TESTS=OFF -DPNG_TOOLS=OFF \
    -DPNG_FRAMEWORK=OFF
SRC_SUBDIR=build/cmake cmake_build glew -DBUILD_UTILS=OFF
cmake_build physfs -DPHYSFS_BUILD_STATIC=OFF -DPHYSFS_BUILD_SHARED=ON \
    -DPHYSFS_BUILD_TEST=OFF -DPHYSFS_BUILD_DOCS=OFF
if [ "$target_system" = Windows ]; then
    # libogg's win32/ogg.def says "LIBRARY ogg", which names the DLL ogg.dll
    # internally while the file is libogg.dll, so everything linked against it
    # fails to load. Only use the .def file for MSVC; MinGW exports all symbols.
    sed -i.bak 's/^if(WIN32 AND BUILD_SHARED_LIBS)$/if(MSVC AND BUILD_SHARED_LIBS)/' "$src/libogg/CMakeLists.txt"
    rm -f "$src/libogg/CMakeLists.txt.bak"
fi
cmake_build libogg -DINSTALL_DOCS=OFF
if [ "$target_system" = Windows ]; then
    # libvorbis passes its MSVC-only win32/*.def export files to every WIN32
    # shared library link; GNU ld (MinGW) rejects them and exports all symbols
    # anyway. Only use the .def files for MSVC.
    sed -i.bak '/^if(WIN32)$/{N;/\.def)/s/if(WIN32)/if(MSVC)/;}' "$src/libvorbis/lib/CMakeLists.txt"
    rm -f "$src/libvorbis/lib/CMakeLists.txt.bak"
fi
cmake_build libvorbis -DBUILD_TESTING=OFF
cmake_build flac -DBUILD_CXXLIBS=OFF -DBUILD_PROGRAMS=OFF -DBUILD_EXAMPLES=OFF \
    -DBUILD_TESTING=OFF -DBUILD_DOCS=OFF -DINSTALL_MANPAGES=OFF -DWITH_OGG=ON

# mpg123: only libmpg123 (its CMake project lives in ports/cmake).
SRC_SUBDIR=ports/cmake cmake_build mpg123 -DBUILD_LIBOUT123=OFF -DBUILD_PROGRAMS=OFF \
    -DNETWORK=OFF

if [ $want_fluid -eq 1 ]; then
# FluidSynth: only the library; no audio drivers or extras beyond what the
# game needs (SDL_mixer feeds it samples and renders through its own callback).
cmake_build fluidsynth \
    -Denable-sdl2=OFF -Denable-sdl3=OFF -Denable-alsa=OFF -Denable-pulseaudio=OFF \
    -Denable-pipewire=OFF -Denable-jack=OFF -Denable-oss=OFF -Denable-dbus=OFF \
    -Denable-readline=OFF -Denable-network=OFF -Denable-aufile=ON \
    -Denable-libsndfile=OFF -Denable-opensles=OFF -Denable-portaudio=OFF \
    -Denable-waveout=OFF -Denable-dsound=OFF -Denable-wasapi=OFF -Denable-coreaudio=OFF \
    -Denable-coremidi=OFF -Denable-midishare=OFF -Denable-oboe=OFF
fi

if [ "$target_system" = Windows ] && command -v "${cc%gcc}objdump" >/dev/null; then
    # Each DLL must carry its own file name internally, or importers can't find it.
    for dll in "$prefix"/bin/*.dll; do
        [ -e "$dll" ] || continue
        iname=$("${cc%gcc}objdump" -p "$dll" | sed -n 's/^Name[[:space:]]*[0-9a-f]* //p' | head -n1)
        [ "$iname" = "$(basename "$dll")" ] || echo "warning: $(basename "$dll") is named $iname internally"
    done
fi

log "done"
echo "Installed into $prefix"
echo "Re-run cmake for d1/ or d2/; the build picks it up automatically."
if [ -n "${CMAKE_TOOLCHAIN_FILE:-}" ]; then
    echo
    echo "Cross compiling: configure the game with the wrapper toolchain file, e.g."
    echo "  cmake -S d1 -B build-d1 -DCMAKE_TOOLCHAIN_FILE=$deps/toolchain-wrapper.cmake"
fi
