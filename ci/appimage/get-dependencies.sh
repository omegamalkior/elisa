#!/bin/sh
# Installs everything needed to build Elisa and bundle it as a portable AppImage (Arch Linux container).
set -eu

echo "Installing build tools and Elisa's dependencies..."
pacman -Syu --noconfirm --needed \
	base-devel cmake ninja git pkgconf libsndfile taglib extra-cmake-modules kdoctools qt6-tools \
	elisa breeze breeze-icons kirigami-addons qqc2-desktop-style qt6-multimedia-ffmpeg \
	kimageformats qt6-imageformats fuse3 pipewire-audio qt6ct

echo "Building the patched Elisa from this branch..."
cmake -S . -B build -G Ninja \
	-DCMAKE_INSTALL_PREFIX=/usr \
	-DCMAKE_BUILD_TYPE=Release \
	-DBUILD_TESTING=OFF -DELISA_ARTIST_MATCHING=ON \
	-DELISA_FORK_BUILD_NUMBER="${BUILD_NUMBER:-0}" \
	-DCMAKE_DISABLE_FIND_PACKAGE_LIBVLC=ON   # use Qt Multimedia (bundled cleanly) instead of VLC
cmake --build build
cmake --build build --target checkArtistQueue
cmake --install build   # replaces Arch's Elisa with ours

# Keep the real decoder: the minimal desktop package provides a stub with
# matching exported symbols but cannot open WAV or FLAC files.
mkdir -p build/artist-decoders
cp -L /usr/lib/libsndfile.so.1 build/artist-decoders/
flac=$(ldd /usr/lib/libsndfile.so.1 | awk '/libFLAC[.]so/ {print $3; exit}')
test -f "$flac"
cp -L "$flac" build/artist-decoders/

echo "Installing debloated packages (smaller AppImage)..."
get-debloated-pkgs --add-common --prefer-nano
