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
            File file = new File(getFilesDir(), "qemu.log");
            if (file.length() > 200000) file.delete();
            java.io.FileDescriptor fd = new FileOutputStream(file, true).getFD();
            Os.dup2(fd, 1);
            Os.dup2(fd, 2);
            Os.setenv("SDL_AUDIODRIVER", getIntent().getBooleanExtra("aaudio", true) ? "aaudio" : "openslES", true);
            log(android.os.Build.MODEL + " Android " + android.os.Build.VERSION.RELEASE);
            new ProcessBuilder("logcat", "-T", "1", "--pid=" + android.os.Process.myPid(), "*:I")
                    .redirectErrorStream(true).redirectOutput(ProcessBuilder.Redirect.appendTo(file)).start();
            if (android.os.Build.VERSION.SDK_INT >= 30)
                for (android.app.ApplicationExitInfo x : getSystemService(android.app.ActivityManager.class).getHistoricalProcessExitReasons(null, 0, 4))
                    log("exit lama: " + x.getProcessName() + " reason=" + x.getReason() + " status=" + x.getStatus() + " " + x.getDescription());
            log("qemu " + String.join(" ", getIntent().getStringArrayExtra("args")));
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
        boolean prio = getIntent().getBooleanExtra("prio", false);
        String chosen = getIntent().getStringExtra("mask");
        String mask = chosen == null && prio ? bigMask() : chosen;
        for (int ms : new int[] { 1500, 6000 }) handler.postDelayed(() -> {
            try {
                if (mask != null) {
                    Process p = new ProcessBuilder("/system/bin/taskset", "-a", "-p", mask, "" + android.os.Process.myPid()).redirectErrorStream(true).start();
                    log("affinity mask " + mask + ", taskset exit " + p.waitFor());
                }
                if (prio) for (String t : new File("/proc/self/task").list()) android.os.Process.setThreadPriority(Integer.parseInt(t), -8);
            } catch (Exception e) { log("affinity/priority: " + e); }
        }, ms);
    }

    private void log(String line) {
        try (FileOutputStream out = new FileOutputStream(new File(getFilesDir(), "qemu.log"), true)) {
            out.write(("[app] " + line + "\n").getBytes());
        } catch (Exception ignored) { }
    }

    private String bigMask() {
        long best = 0, mask = 0;
        for (int c = 0; c < Runtime.getRuntime().availableProcessors(); c++) {
            try (java.io.BufferedReader in = new java.io.BufferedReader(new java.io.FileReader("/sys/devices/system/cpu/cpu" + c + "/cpufreq/cpuinfo_max_freq"))) {
                long f = Long.parseLong(in.readLine().trim());
                if (f > best) { best = f; mask = 0; }
                if (f == best) mask |= 1L << c;
            } catch (Exception ignored) { }
        }
        return mask == 0 ? null : Long.toHexString(mask);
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
            Menu m = menu.getMenu();
            m.add(getString(R.string.keyboard)).setOnMenuItemClickListener(i -> { showTextInput(0, 0, 1, 1); return true; });
            SubMenu keys = m.addSubMenu("Keys");
            key(keys, "Ctrl+Alt+Del", 113, 57, 112);
            key(keys, "Esc", 111);
            key(keys, "Tab", 61);
            key(keys, "Enter", 66);
            key(keys, "Ctrl+C", 113, 31);
            key(keys, "Alt+Tab", 57, 61);
            key(keys, "Alt+F4", 57, 134);
            key(keys, "F1", 131);
            key(keys, "F2", 132);
            key(keys, "F12", 142);
            SubMenu mouse = m.addSubMenu("Mouse");
            mouse.add("Left click").setOnMenuItemClickListener(i -> { click(1); return true; });
            mouse.add("Right click").setOnMenuItemClickListener(i -> { click(2); return true; });
            m.add(getString(R.string.rotate)).setOnMenuItemClickListener(i -> {
                setRequestedOrientation(getResources().getConfiguration().orientation == 1
                        ? ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE : ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT);
                return true;
            });
            m.add("QEMU Log").setOnMenuItemClickListener(i -> { showLog(); return true; });
            m.add(getString(R.string.poweroff)).setOnMenuItemClickListener(i -> { finish(); return true; });
            menu.show();
        });
    }
    private void key(SubMenu menu, String name, int... codes) {
        menu.add(name).setOnMenuItemClickListener(i -> { press(codes); return true; });
    }

    private void click(int button) {
        onNativeMouse(button, MotionEvent.ACTION_DOWN, 0, 0, true);
        handler.postDelayed(() -> onNativeMouse(0, MotionEvent.ACTION_UP, 0, 0, true), 60);
    }
    private void press(int... keys) {
        for (int k : keys) onNativeKeyDown(k);
        handler.postDelayed(() -> { for (int k : keys) onNativeKeyUp(k); }, 100);
    }
    private String readLog() {
        try {
            String s = new String(java.nio.file.Files.readAllBytes(new File(getFilesDir(), "qemu.log").toPath()));
            return s.substring(Math.max(0, s.length() - 8000));
        } catch (Exception e) { return e.toString(); }
    }
    private void showLog() {
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("QEMU Log").setMessage(readLog())
                .setPositiveButton("OK", null).setNeutralButton("Share ZIP", (d, w) -> shareLog()).show();
        handler.postDelayed(new Runnable() {
            public void run() {
                if (!dialog.isShowing()) return;
                dialog.setMessage(readLog());
                handler.postDelayed(this, 1000);
            }
        }, 1000);
    }
    private void shareLog() {
        try {
            android.content.ContentValues values = new android.content.ContentValues();
            values.put("_display_name", "qemulator-log-" + System.currentTimeMillis() + ".zip");
            values.put("mime_type", "application/zip");
            android.net.Uri uri = getContentResolver().insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            try (java.util.zip.ZipOutputStream zip = new java.util.zip.ZipOutputStream(getContentResolver().openOutputStream(uri))) {
                zip.putNextEntry(new java.util.zip.ZipEntry("qemu.log"));
                java.nio.file.Files.copy(new File(getFilesDir(), "qemu.log").toPath(), zip);
            }
            android.content.Intent send = new android.content.Intent(android.content.Intent.ACTION_SEND).setType("application/zip")
                    .putExtra(android.content.Intent.EXTRA_STREAM, uri).addFlags(1);
            startActivity(android.content.Intent.createChooser(send, "Share log"));
        } catch (Exception e) { log("share: " + e); }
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
