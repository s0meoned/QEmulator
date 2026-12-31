#!/usr/bin/env bash
set -e
git pull --rebase
python3 - <<'PY'
p = '.github/workflows/virgl.yml'
s = open(p).read()
shim = r'''# header pengganti AOSP yang gak ada di NDK
mkdir -p shim/log shim/cutils
cat > shim/log/log.h <<'H'
#pragma once
#include <android/log.h>
#define LOG_PRI(prio, tag, ...) __android_log_print(prio, tag, __VA_ARGS__)
H
cat > shim/cutils/properties.h <<'H'
#pragma once
#include <string.h>
#include <sys/system_properties.h>
#define PROPERTY_VALUE_MAX PROP_VALUE_MAX
static inline int property_get(const char *key, char *value, const char *def) {
  int len = __system_property_get(key, value);
  if (len > 0) return len;
  value[0] = '\0';
  if (def) strncat(value, def, PROP_VALUE_MAX - 1);
  return (int)strlen(value);
}
H
'''
block = ''.join(' ' * 10 + l if l.strip() else l for l in shim.splitlines(True))
if 'shim/log' not in s:
    mark = '          cat > cross.ini'
    assert mark in s and "c_args = ['-fPIC']" in s
    s = s.replace(mark, block + mark, 1)
    s = s.replace("c_args = ['-fPIC']",
        "c_args = ['-fPIC', '-I$PWD/shim']\n          c_link_args = ['-llog']")
    open(p, 'w').write(s)
PY
git add .github/workflows/virgl.yml
git commit -m "virgl: shim log.h & properties.h"
git push
