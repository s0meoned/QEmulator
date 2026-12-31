#!/usr/bin/env bash
set -e
git pull --rebase
cat > src/main/java/app/qemulator/QemuSdlActivity.java <<'E'
package app.qemulator;

import android.os.Bundle;
import android.system.Os;
import java.io.File;
import java.io.FileOutputStream;

public class QemuSdlActivity extends org.libsdl.app.SDLActivity {
    @Override
    protected void onCreate(Bundle state) {
        try {
            Os.setenv("TMPDIR", getCacheDir().getPath(), true);
            FileOutputStream log = new FileOutputStream(new File(getFilesDir(), "qemu.log"));
            Os.dup2(log.getFD(), 2);
        } catch (Exception e) {
            android.util.Log.e("QEmulator", "setup", e);
        }
        super.onCreate(state);
    }
    @Override
    protected String[] getLibraries() {
        return new String[] { "SDL2", "qemu" };
    }
    @Override
    protected String[] getArguments() {
        return getIntent().getStringArrayExtra("args");
    }
}
E
python3 - <<'PY'
def patch(path, old, new):
    s = open(path).read()
    if old not in s and new in s: return
    assert old in s, f"gagal patch {path}: {old}"
    open(path, "w").write(s.replace(old, new, 1))
patch("src/main/java/MainActivity.kt", "ctx.startActivity(Intent(ctx, SdlTestActivity::class.java)); return",
'''copyAssets(ctx, "pc-bios")
            val a = args(vm).toMutableList()
            val i = a.indexOf("-vnc")
            a.removeAt(i); a.removeAt(i)
            a += listOf("-L", File(ctx.filesDir, "pc-bios").path, "-display", "sdl", "-usb", "-device", "usb-tablet")
            ctx.startActivity(Intent(ctx, QemuSdlActivity::class.java).putExtra("args", a.toTypedArray())); return''')
patch("src/main/AndroidManifest.xml", '".SdlTestActivity"', '".QemuSdlActivity"')
w = ".github/workflows/build.yml"
patch(w, "jobs:\n", "permissions:\n  contents: read\n  actions: read\njobs:\n")
patch(w, "      - run: gradle assembleDebug", """      - name: Ambil libqemu.so
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          ID=$(gh run list -w qemu.yml -s success -L 1 --json databaseId -q '.[0].databaseId')
          gh run download $ID -n qemu-arm64 -D src/main/jniLibs/arm64-v8a
          test -f src/main/jniLibs/arm64-v8a/libqemu.so
      - run: gradle assembleDebug""")
PY
rm -f src/main/java/app/qemulator/SdlTestActivity.java
git add -A src .github/workflows/build.yml
git commit -m "sambung QEMU SDL"
git push
