#!/usr/bin/env bash
set -e
git pull --rebase
python3 - <<'PY'
import re
p = ".github/workflows/qemu.yml"
s = open(p).read()
if "libqemu.so" not in s:
    assert "--disable-guest-agent" in s
    s = s.replace("--disable-guest-agent", "--disable-guest-agent --disable-pie --extra-cflags=-fPIC", 1)
    new = """          ninja -k 0 -C build qemu-system-x86_64 > ninja.log 2>&1 || true
          CMD=$(ninja -C build -t commands qemu-system-x86_64 | tail -1)
          (cd build && eval "$CMD -shared -o libqemu.so") > link.log 2>&1 || { grep -h -A3 'error:' ninja.log link.log | head -80; exit 1; }
          $T/llvm-nm -D build/libqemu.so | grep SDL_main
"""
    s, n = re.subn(r"^ +ninja .*-C build qemu-system-x86_64.*\n", lambda m: new, s, count=1, flags=re.M)
    assert n == 1, "baris ninja tidak ketemu"
    s = s.replace("path: qemu-11.2.0/build/qemu-system-x86_64", "path: qemu-11.2.0/build/libqemu.so")
    open(p, "w").write(s)
PY
git commit -am "tahap 3b: libqemu.so"
git push
