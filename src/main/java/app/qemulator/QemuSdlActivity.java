package app.qemulator;

import android.content.pm.ActivityInfo;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.system.Os;
import android.view.Gravity;
import android.view.KeyEvent;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.PopupMenu;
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
        ImageButton more = new ImageButton(this);
        more.setImageResource(R.drawable.ic_more);
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(0xAA3F4759);
        more.setBackground(circle);
        float d = getResources().getDisplayMetrics().density;
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams((int) (44 * d), (int) (44 * d), Gravity.TOP | Gravity.END);
        p.setMargins(0, (int) (32 * d), (int) (12 * d), 0);
        addContentView(more, p);
        more.setOnClickListener(v -> {
            PopupMenu menu = new PopupMenu(this, v);
            int[] items = { R.string.keyboard, R.string.rotate, 0, 1, R.string.poweroff };
            for (int id : items) {
                if (id == 0) menu.getMenu().add(0, 0, 0, "Ctrl+Alt+Del");
                else if (id == 1) menu.getMenu().add(0, 1, 0, "Esc");
                else menu.getMenu().add(0, id, 0, id);
            }
            menu.setOnMenuItemClickListener(item -> {
                int id = item.getItemId();
                if (id == R.string.keyboard) showTextInput(0, 0, 1, 1);
                else if (id == R.string.rotate) setRequestedOrientation(getResources().getConfiguration().orientation == 1
                        ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT);
                else if (id == 0) press(KeyEvent.KEYCODE_CTRL_LEFT, KeyEvent.KEYCODE_ALT_LEFT, KeyEvent.KEYCODE_FORWARD_DEL);
                else if (id == 1) press(KeyEvent.KEYCODE_ESCAPE);
                else finish();
                return true;
            });
            menu.show();
        });
    }
    private void press(int... keys) {
        for (int k : keys) onNativeKeyDown(k);
        new android.os.Handler(getMainLooper()).postDelayed(() -> {
            for (int k : keys) onNativeKeyUp(k);
        }, 100);
    }
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint) { }
    @Override
    protected String[] getLibraries() { return new String[] { "SDL2", "qemu" }; }
    @Override
    protected String[] getArguments() { return getIntent().getStringArrayExtra("args"); }
}
