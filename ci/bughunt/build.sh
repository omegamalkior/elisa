#!/bin/sh
# Builds Elisa with its unit tests in the Arch container. $1 = plain | asan
set -eu
pacman -Syu --noconfirm --needed \
	base-devel cmake ninja git extra-cmake-modules kdoctools qt6-tools \
	elisa breeze breeze-icons kirigami-addons qqc2-desktop-style qt6-multimedia-ffmpeg \
	kimageformats qt6-imageformats pipewire-audio plasma-integration \
	xorg-server-xvfb xdotool openbox ffmpeg python-pillow python-mutagen sqlite \
	tesseract tesseract-data-eng unzip libarchive glib2 dbus ttf-dejavu noto-fonts noto-fonts-cjk noto-fonts-emoji mesa

flags=""
if [ "$1" = asan ]; then
	flags="-fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=null"
fi
cmake -S . -B build -G Ninja \
	-DCMAKE_INSTALL_PREFIX=/usr \
	-DCMAKE_BUILD_TYPE=RelWithDebInfo \
	-DBUILD_TESTING=ON \
	-DCMAKE_CXX_FLAGS="$flags" -DCMAKE_C_FLAGS="$flags" \
	-DCMAKE_EXE_LINKER_FLAGS="$flags" -DCMAKE_SHARED_LINKER_FLAGS="$flags" \
	-DCMAKE_DISABLE_FIND_PACKAGE_LIBVLC=ON
cmake --build build
cmake --install build
