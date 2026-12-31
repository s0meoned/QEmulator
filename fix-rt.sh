#!/usr/bin/env bash
set -e
git pull --rebase
python3 - <<'PY'
p = ".github/workflows/qemu.yml"
s = open(p).read()
step = """cat > shm.c <<'C'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/types.h>
static void path(char *b, size_t n, const char *name) {
    const char *t = getenv("TMPDIR");
    snprintf(b, n, "%s/%s", t ? t : "/data/local/tmp", name[0] == '/' ? name + 1 : name);
}
int shm_open(const char *name, int flags, mode_t mode) {
    char b[512]; path(b, sizeof b, name);
    return open(b, flags | O_CLOEXEC, mode);
}
int shm_unlink(const char *name) {
    char b[512]; path(b, sizeof b, name);
    return unlink(b);
}
C
$T/aarch64-linux-android28-clang -fPIC -c shm.c -o shm.o
S=$T/../sysroot/usr
$T/llvm-ar rcs librt.a shm.o
sudo cp librt.a $S/lib/aarch64-linux-android/
printf 'int shm_open(const char *, int, mode_t);\\nint shm_unlink(const char *);\\n' | sudo tee -a $S/include/sys/mman.h
"""
block = "".join("          " + l + "\n" for l in step.splitlines())
if "shm.c" not in s:
    mark = "          ./configure"
    assert mark in s, "baris configure tidak ketemu"
    s = s.replace(mark, block + mark, 1)
    open(p, "w").write(s)
PY
git commit -am "fix shm_open"
git push
