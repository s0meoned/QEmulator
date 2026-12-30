#!/usr/bin/env bash
set -e
git pull --rebase
cat > .github/workflows/deps.yml <<'E'
name: Build Deps
on:
  workflow_dispatch:
  push:
    paths: ['.github/workflows/deps.yml']
jobs:
  deps:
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
          ls -l prefix/lib
      - uses: actions/upload-artifact@v4
        with: { name: deps-arm64, path: prefix }
E
git add .github/workflows/deps.yml
git commit -m "tahap 2: GLib dan Pixman"
git push
