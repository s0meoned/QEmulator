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
