#!/usr/bin/env bash
set -e
cd /workspaces/QEmulator
git pull --rebase
python3 - <<'PY'
def sub(p, old, new):
    s = open(p).read()
    if new in s: return
    assert s.count(old) == 1, (p, old)
    open(p, 'w').write(s.replace(old, new))
q = '.github/workflows/qemu.yml'
sub(q, "    steps:\n", """    permissions:
      contents: read
      actions: read
    steps:
      - name: Ambil VirGL
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          ID=$(gh run list -R $GITHUB_REPOSITORY -w virgl.yml -s success -L 1 --json databaseId -q '.[0].databaseId')
          gh run download $ID -R $GITHUB_REPOSITORY -n virgl-arm64 -D prefix
""")
sub(q, "--enable-slirp ", "--enable-slirp --enable-opengl --enable-virglrenderer --extra-ldflags=-llog ")
m = 'src/main/java/MainActivity.kt'
sub(m, '"std cirrus vmware virtio"', '"std cirrus vmware virtio virtio-gl"')
sub(m, '"-vga", g("vga"),', '"-vga", if (g("vga") != "virtio-gl") g("vga") else if (sdl) "none" else "virtio",')
sub(m, '    if (g("disk") == "scsi") a += listOf("-device", "lsi53c895a")\n',
       '    if (g("vga") == "virtio-gl" && sdl) a += listOf("-device", "virtio-vga-gl")\n    if (g("disk") == "scsi") a += listOf("-device", "lsi53c895a")\n')
sub(m, 'listOf("-display", "sdl")', 'listOf("-display", if (vm["vga"] == "virtio-gl") "sdl,gl=es" else "sdl")')
PY
git add .github/workflows/qemu.yml src/main/java/MainActivity.kt
git commit -m "virgl: aktifin virtio-vga-gl"
git push
