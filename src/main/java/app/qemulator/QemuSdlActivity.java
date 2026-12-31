package app.qemulator;

import android.app.AlertDialog;
import android.graphics.drawable.GradientDrawable;
import android.content.pm.ActivityInfo;
import android.os.Bundle;
import android.os.Handler;
import android.system.Os;
import android.view.*;
import android.widget.*;
import java.io.File;
import java.io.FileOutputStream;

public class QemuSdlActivity extends org.libsdl.app.SDLActivity {
    private Handler handler;
    private ImageButton more;
    private View pad;
    private boolean drag;

    @Override
    protected void onCreate(Bundle state) {
        try {
            Os.setenv("TMPDIR", getCacheDir().getPath(), true);
            Os.dup2(new FileOutputStream(new File(getFilesDir(), "qemu.log")).getFD(), 2);
        } catch (Exception e) {
            android.util.Log.e("QEmulator", "setup", e);
        }
        super.onCreate(state);
        if (mLayout == null || mSurface == null) return;
        handler = new Handler(getMainLooper());
        mLayout.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol || b - t != ob - ot) handler.post(() -> fit(r - l, b - t));
        });
        addTouchpad();
        addMenu();
        String mask = getIntent().getStringExtra("mask");
        if (mask != null) for (int ms : new int[] { 1000, 5000 }) handler.postDelayed(() -> {
            try {
                Runtime.getRuntime().exec(new String[] { "/system/bin/taskset", "-a", "-p", mask, "" + android.os.Process.myPid() });
            } catch (Exception e) {
                android.util.Log.e("QEmulator", "affinity", e);
            }
        }, ms);
    }

    private void fit(int width, int height) {
        int w = Math.min(width, height * 4 / 3);
        RelativeLayout.LayoutParams p = new RelativeLayout.LayoutParams(w, w * 3 / 4);
        p.addRule(RelativeLayout.CENTER_IN_PARENT);
        mSurface.setLayoutParams(p);
        if (more != null) { more.setTranslationX(0); more.setTranslationY(0); }
    }

    private void addTouchpad() {
        pad = new View(this);
        Runnable hold = () -> {
            drag = true;
            onNativeMouse(1, MotionEvent.ACTION_DOWN, 0, 0, true);
            pad.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
        };
        pad.setOnTouchListener(new View.OnTouchListener() {
            float x, y, travel; int fingers;
            public boolean onTouch(View v, MotionEvent e) {
                int a = e.getActionMasked();
                if (a == MotionEvent.ACTION_DOWN) {
                    x = e.getX(); y = e.getY(); travel = 0; fingers = 1;
                    handler.postDelayed(hold, 350);
                } else if (a == MotionEvent.ACTION_POINTER_DOWN) {
                    fingers = 2; handler.removeCallbacks(hold);
                } else if (a == MotionEvent.ACTION_MOVE) {
                    float dx = e.getX() - x, dy = e.getY() - y;
                    x = e.getX(); y = e.getY(); travel += Math.abs(dx) + Math.abs(dy);
                    if (travel > 20 && !drag) handler.removeCallbacks(hold);
                    if (fingers == 1) onNativeMouse(drag ? 1 : 0, MotionEvent.ACTION_MOVE, dx, dy, true);
                } else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_CANCEL) {
                    handler.removeCallbacks(hold);
                    if (drag) { drag = false; onNativeMouse(0, MotionEvent.ACTION_UP, 0, 0, true); }
                    else if (a == MotionEvent.ACTION_UP && travel <= 20) click(fingers > 1 ? 2 : 1);
                }
                return true;
            }
        });
        addContentView(pad, new FrameLayout.LayoutParams(-1, -1));
    }

    private void addMenu() {
        float d = getResources().getDisplayMetrics().density;
        more = new ImageButton(this);
        more.setImageResource(R.drawable.ic_more);
        GradientDrawable circle = new GradientDrawable();
        circle.setShape(GradientDrawable.OVAL);
        circle.setColor(0xAA3F4759);
        more.setBackground(circle);
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams((int) (44 * d), (int) (44 * d), Gravity.TOP | Gravity.END);
        p.setMargins(0, (int) (16 * d), (int) (16 * d), 0);
        addContentView(more, p);
        more.setOnTouchListener(new View.OnTouchListener() {
            float x, y; boolean moved;
            public boolean onTouch(View v, MotionEvent e) {
                int a = e.getActionMasked();
                if (a == MotionEvent.ACTION_DOWN) { x = e.getRawX(); y = e.getRawY(); moved = false; }
                if (a == MotionEvent.ACTION_MOVE && (moved || Math.hypot(e.getRawX() - x, e.getRawY() - y) > 16)) {
                    moved = true;
                    View box = (View) v.getParent();
                    v.setTranslationX(Math.max(-v.getLeft(), Math.min(box.getWidth() - v.getRight(), v.getTranslationX() + e.getRawX() - x)));
                    v.setTranslationY(Math.max(-v.getTop(), Math.min(box.getHeight() - v.getBottom(), v.getTranslationY() + e.getRawY() - y)));
                    x = e.getRawX(); y = e.getRawY();
                }
                if (a == MotionEvent.ACTION_UP && !moved) v.performClick();
                return true;
            }
        });
        more.setOnClickListener(v -> {
            PopupMenu menu = new PopupMenu(this, v);
            String[] items = { getString(R.string.keyboard), getString(R.string.rotate), "Ctrl+Alt+Del", "Esc", "QEMU Log", getString(R.string.poweroff) };
            for (int i = 0; i < items.length; i++) menu.getMenu().add(0, i, i, items[i]);
            menu.setOnMenuItemClickListener(item -> {
                int id = item.getItemId();
                if (id == 0) showTextInput(0, 0, 1, 1);
                else if (id == 1) setRequestedOrientation(getResources().getConfiguration().orientation == 1
                        ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT);
                else if (id == 2) press(KeyEvent.KEYCODE_CTRL_LEFT, KeyEvent.KEYCODE_ALT_LEFT, KeyEvent.KEYCODE_FORWARD_DEL);
                else if (id == 3) press(KeyEvent.KEYCODE_ESCAPE);
                else if (id == 4) showLog();
                else finish();
                return true;
            });
            menu.show();
        });
    }

    private void click(int button) {
        onNativeMouse(button, MotionEvent.ACTION_DOWN, 0, 0, true);
        handler.postDelayed(() -> onNativeMouse(0, MotionEvent.ACTION_UP, 0, 0, true), 60);
    }
    private void press(int... keys) {
        for (int k : keys) onNativeKeyDown(k);
        handler.postDelayed(() -> { for (int k : keys) onNativeKeyUp(k); }, 100);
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
    @Override
    protected void onDestroy() { super.onDestroy(); System.exit(0); }
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint) { }
    @Override
    protected String[] getLibraries() { return new String[] { "SDL2", "qemu" }; }
    @Override
    protected String[] getArguments() { return getIntent().getStringArrayExtra("args"); }
}
