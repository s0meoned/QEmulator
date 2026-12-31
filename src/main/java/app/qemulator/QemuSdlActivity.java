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
import android.view.MotionEvent;
import android.view.View;
import android.app.AlertDialog;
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
        overridePendingTransition(android.R.anim.fade_in, android.R.anim.fade_out);
        View pad = new View(this);
        pad.setOnTouchListener(new View.OnTouchListener() {
            float x, y, travel; int fingers;
            public boolean onTouch(View v, MotionEvent e) {
                int a = e.getActionMasked();
                if (a == MotionEvent.ACTION_DOWN) { x = e.getX(); y = e.getY(); travel = 0; fingers = 1; }
                fingers = Math.max(fingers, e.getPointerCount());
                if (a == MotionEvent.ACTION_MOVE) {
                    float dx = e.getX() - x, dy = e.getY() - y;
                    x = e.getX(); y = e.getY(); travel += Math.abs(dx) + Math.abs(dy);
                    if (fingers == 1) onNativeMouse(0, MotionEvent.ACTION_MOVE, dx, dy, true);
                }
                if (a == MotionEvent.ACTION_UP && travel < 20 && e.getEventTime() - e.getDownTime() < 300) click(fingers > 1 ? 2 : 1);
                return true;
            }
        });
        addContentView(pad, new FrameLayout.LayoutParams(-1, -1));
        ImageButton more = new ImageButton(this);
        more.setImageResource(R.drawable.ic_more);
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(0xAA3F4759);
        more.setBackground(circle);
        float d = getResources().getDisplayMetrics().density;
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams((int) (34 * d), (int) (34 * d), Gravity.TOP | Gravity.END);
        p.setMargins(0, (int) (32 * d), (int) (12 * d), 0);
        addContentView(more, p);
        more.setOnTouchListener(new View.OnTouchListener() {
            float x, y; boolean moved;
            public boolean onTouch(View v, MotionEvent e) {
                if (e.getAction() == MotionEvent.ACTION_DOWN) { x = e.getRawX(); y = e.getRawY(); moved = false; }
                if (e.getAction() == MotionEvent.ACTION_MOVE && (moved || Math.hypot(e.getRawX() - x, e.getRawY() - y) > 16)) {
                    moved = true;
                    v.setTranslationX(v.getTranslationX() + e.getRawX() - x);
                    v.setTranslationY(v.getTranslationY() + e.getRawY() - y);
                    x = e.getRawX(); y = e.getRawY();
                }
                if (e.getAction() == MotionEvent.ACTION_UP && !moved) v.performClick();
                return true;
            }
        });
        more.setOnClickListener(v -> {
            PopupMenu menu = new PopupMenu(this, v);
            int[] items = { R.string.keyboard, R.string.rotate, 0, 1, R.string.poweroff };
            for (int id : items) {
                if (id == 0) menu.getMenu().add(0, 0, 0, "Ctrl+Alt+Del");
                else if (id == 1) menu.getMenu().add(0, 1, 0, "Esc");
                else menu.getMenu().add(0, id, 0, id);
            }
            menu.getMenu().add(0, 2, 0, "QEMU Log");
            menu.setOnMenuItemClickListener(item -> {
                int id = item.getItemId();
                if (id == R.string.keyboard) showTextInput(0, 0, 1, 1);
                else if (id == R.string.rotate) setRequestedOrientation(getResources().getConfiguration().orientation == 1
                        ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT);
                else if (id == 0) press(KeyEvent.KEYCODE_CTRL_LEFT, KeyEvent.KEYCODE_ALT_LEFT, KeyEvent.KEYCODE_FORWARD_DEL);
                else if (id == 1) press(KeyEvent.KEYCODE_ESCAPE);
                else if (id == 2) showLog();
                else finish();
                return true;
            });
            menu.show();
        });
    }
    private void click(int button) {
        onNativeMouse(button, MotionEvent.ACTION_DOWN, 0, 0, true);
        new android.os.Handler(getMainLooper()).postDelayed(() -> onNativeMouse(0, MotionEvent.ACTION_UP, 0, 0, true), 60);
    }
    private void showLog() {
        String text;
        try {
            text = new String(java.nio.file.Files.readAllBytes(new File(getFilesDir(), "qemu.log").toPath()));
        } catch (Exception e) { text = e.toString(); }
        new AlertDialog.Builder(this).setTitle("QEMU Log").setMessage(text.isEmpty() ? "(kosong)" : text).setPositiveButton("OK", null).show();
    }
    @Override
    public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) getWindow().getDecorView().setSystemUiVisibility(5894);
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
