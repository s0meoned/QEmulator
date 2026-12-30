#!/usr/bin/env bash
set -e
git pull --rebase
cat > .github/workflows/qemu.yml <<'E'
name: Build QEMU
on:
  workflow_dispatch:
  push:
    paths: ['.github/workflows/qemu.yml']
jobs:
  qemu:
    runs-on: ubuntu-latest
    steps:
      - run: sudo apt-get update && sudo apt-get install -y ninja-build pkg-config && pipx install meson
      - name: Compile GLib dan Pixman
        run: |
          T=$ANDROID_NDK_LATEST_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin
          P=$PWD/prefix
          cat > cross.ini <<EOF
          [binaries]
          c = '$T/aarch64-linux-android28-clang'
          cpp = '$T/aarch64-linux-android28-clang++'
          ar = '$T/llvm-ar'
          strip = '$T/llvm-strip'
          ranlib = '$T/llvm-ranlib'
          pkg-config = 'pkg-config'
          [built-in options]
          c_args = ['-fPIC']
          [host_machine]
          system = 'android'
          cpu_family = 'aarch64'
          cpu = 'aarch64'
          endian = 'little'
          EOF
          curl -fsSL https://download.gnome.org/sources/glib/2.82/glib-2.82.5.tar.xz | tar xJ
          curl -fsSL https://www.cairographics.org/releases/pixman-0.44.2.tar.gz | tar xz
          OPT="--cross-file $PWD/cross.ini --prefix $P --libdir lib --default-library static --buildtype release"
          meson setup b-glib glib-2.82.5 $OPT -Dtests=false -Dnls=disabled -Dxattr=false -Dlibmount=disabled -Dselinux=disabled
          meson install -C b-glib
          meson setup b-pixman pixman-0.44.2 $OPT -Dtests=disabled -Ddemos=disabled -Da64-neon=disabled
          meson install -C b-pixman
          curl -fsSL https://gitlab.freedesktop.org/slirp/libslirp/-/archive/v4.9.1/libslirp-v4.9.1.tar.gz | tar xz
          meson setup b-slirp libslirp-v4.9.1 $OPT
          meson install -C b-slirp
          curl -fsSL https://github.com/libsdl-org/SDL/releases/download/release-2.30.11/SDL2-2.30.11.tar.gz | tar xz
          cmake -S SDL2-2.30.11 -B b-sdl -G Ninja -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK_LATEST_HOME/build/cmake/android.toolchain.cmake -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 -DCMAKE_INSTALL_PREFIX=$P -DCMAKE_INSTALL_LIBDIR=lib -DSDL_STATIC=OFF -DSDL_TEST=OFF -DCMAKE_BUILD_TYPE=Release
          cmake --build b-sdl
          cmake --install b-sdl
      - name: Compile QEMU
        run: |
          T=$ANDROID_NDK_LATEST_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin
          P=$PWD/prefix
          printf '#!/bin/sh\nPKG_CONFIG_LIBDIR=%s/lib/pkgconfig exec pkg-config --static "$@"\n' $P > pc.sh
          chmod +x pc.sh
          export PKG_CONFIG=$PWD/pc.sh
          curl -fsSL https://download.qemu.org/qemu-11.2.0.tar.xz | tar xJ
          cd qemu-11.2.0
          ./configure --target-list=x86_64-softmmu --cross-prefix=$T/llvm- --cc=$T/aarch64-linux-android28-clang --cxx=$T/aarch64-linux-android28-clang++ --host-cc=gcc --prefix=/qemu --without-default-features --enable-tcg --enable-pixman --enable-sdl --enable-vnc --enable-slirp --disable-werror --disable-docs --disable-tools --disable-guest-agent || { tail -60 build/meson-logs/meson-log.txt; exit 1; }
          ninja -C build qemu-system-x86_64
      - uses: actions/upload-artifact@v4
        with: { name: qemu-arm64, path: qemu-11.2.0/build/qemu-system-x86_64 }
E
git add .github/workflows/qemu.yml
git commit -m 'tahap 3a: compile QEMU'
git push
