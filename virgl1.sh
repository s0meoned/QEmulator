#!/usr/bin/env bash
set -e
git pull --rebase
cat > .github/workflows/virgl.yml <<'E'
name: Build VirGL
on:
  workflow_dispatch:
  push:
    paths: ['.github/workflows/virgl.yml']
jobs:
  virgl:
    runs-on: ubuntu-latest
    steps:
      - run: sudo apt-get update && sudo apt-get install -y ninja-build pkg-config python3-yaml && pipx install meson
      - name: Compile libepoxy dan virglrenderer
        run: |
          T=$ANDROID_NDK_LATEST_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin
          P=$PWD/prefix
          cat > cross.ini <<EOF
          [binaries]
          c = '$T/aarch64-linux-android30-clang'
          cpp = '$T/aarch64-linux-android30-clang++'
          ar = '$T/llvm-ar'
          strip = '$T/llvm-strip'
          pkg-config = 'pkg-config'
          [properties]
          pkg_config_libdir = '$P/lib/pkgconfig'
          [built-in options]
          c_args = ['-fPIC']
          [host_machine]
          system = 'android'
          cpu_family = 'aarch64'
          cpu = 'aarch64'
          endian = 'little'
          EOF
          OPT="--cross-file $PWD/cross.ini --prefix $P --libdir lib --default-library static --buildtype release"
          git clone --depth 1 -b 1.5.10 https://github.com/anholt/libepoxy.git
          meson setup b-epoxy libepoxy $OPT -Degl=yes -Dglx=no -Dx11=false -Dtests=false
          meson install -C b-epoxy
          URL=https://gitlab.freedesktop.org/virgl/virglrenderer.git
          git clone --depth 1 -b 1.3.0 $URL vr || git clone --depth 1 -b virglrenderer-1.3.0 $URL vr
          meson setup b-virgl vr $OPT -Dplatforms=egl -Dtests=false
          meson install -C b-virgl
      - uses: actions/upload-artifact@v4
        with: { name: virgl-arm64, path: prefix }
E
git add .github/workflows/virgl.yml
git commit -m "virgl tahap 1"
git push
