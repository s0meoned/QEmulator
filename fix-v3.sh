#!/usr/bin/env bash
set -e
git pull --rebase
cat > src/main/java/MainActivity.kt <<'QEOF'
@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
package app.qemulator

import android.content.*
import android.net.Uri
import android.os.*
import java.lang.Process
import android.provider.OpenableColumns
import androidx.activity.*
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.unit.sp
import androidx.activity.compose.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.io.File
import kotlin.concurrent.thread
import kotlin.math.roundToInt
import org.json.JSONArray
import org.json.JSONObject

val defaults = mapOf("name" to "", "folder" to "", "display" to "SDL", "machine" to "pc", "cpu" to "qemu64", "cores" to "2", "ram" to "1024",
    "vga" to "std", "sound" to "none", "net" to "user", "boot" to "d", "hda" to "", "hdb" to "", "cdrom" to "", "fda" to "", "extra" to "")

fun args(v: Map<String, String>): List<String> {
    fun g(k: String) = v[k].orEmpty()
    val a = mutableListOf("-M", g("machine"), "-cpu", g("cpu"), "-smp", g("cores"), "-m", g("ram"), "-vga", g("vga"), "-boot", g("boot"))
    for (d in listOf("hda", "hdb", "cdrom", "fda")) if (g(d).isNotBlank()) a += listOf("-$d", g(d))
    a += if (g("net") == "none") listOf("-nic", "none") else listOf("-nic", "user,model=${g("net").replace("user", "e1000")}")
    if (g("sound") != "none") a += listOf("-device", g("sound"))
    a += g("extra").split(" ").filter { it.isNotBlank() }
    return a
}

fun copyAssets(ctx: Context, path: String) {
    val kids = ctx.assets.list(path).orEmpty()
    val out = File(ctx.filesDir, path)
    if (kids.isEmpty()) ctx.assets.open(path).use { i -> out.outputStream().use { i.copyTo(it) } }
    else { out.mkdirs(); kids.forEach { copyAssets(ctx, "$path/$it") } }
}

object Vnc { var process: Process? = null }

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val dark = isSystemInDarkTheme()
            val colors = if (Build.VERSION.SDK_INT >= 31) {
                if (dark) dynamicDarkColorScheme(this) else dynamicLightColorScheme(this)
            } else if (dark) darkColorScheme() else lightColorScheme()
            MaterialExpressiveTheme(colorScheme = colors, motionScheme = MotionScheme.expressive()) { App() }
        }
    }
}

@Composable
fun App() {
    val ctx = LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("vm", Context.MODE_PRIVATE) }
    val vms = remember {
        val list = mutableStateListOf<Map<String, String>>()
        val saved = JSONArray(prefs.getString("vms", "[]"))
        for (i in 0 until saved.length()) {
            val j = saved.getJSONObject(i)
            list.add(defaults.mapValues { j.optString(it.key, it.value) })
        }
        list
    }
    fun save() = prefs.edit().putString("vms", JSONArray(vms.map { JSONObject(it) }).toString()).apply()
    var page by remember { mutableStateOf("home") }
    var index by remember { mutableStateOf(0) }
    val folders = remember { mutableStateListOf<String>().apply { val f = JSONArray(prefs.getString("folders", "[]")); for (i in 0 until f.length()) add(f.getString(i)) } }
    fun saveFolders() = prefs.edit().putString("folders", JSONArray(folders.toList()).toString()).apply()
    var folder by remember { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }
    var ask by remember { mutableStateOf(false) }
    var newName by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }
    BackHandler(page != "home" || folder != "" || menu) { if (menu) menu = false else if (page != "home") page = "home" else folder = "" }

    fun start(vm: Map<String, String>) {
        runCatching {
            copyAssets(ctx, "pc-bios")
            val a = args(vm) + listOf("-L", File(ctx.filesDir, "pc-bios").path)
            if (vm["display"] == "SDL") {
                val all = a + listOf("-display", "sdl", "-accel", "tcg,thread=multi,tb-size=256")
                ctx.startActivity(Intent(ctx, QemuSdlActivity::class.java).putExtra("args", all.toTypedArray()))
            } else {
                Vnc.process?.destroy()
                val dir = ctx.applicationInfo.nativeLibraryDir
                val pb = ProcessBuilder(listOf("$dir/libqemu-system-x86_64.so") + a + listOf("-vnc", "127.0.0.1:0"))
                    .redirectErrorStream(true).redirectOutput(File(ctx.filesDir, "qemu.log"))
                pb.environment()["LD_LIBRARY_PATH"] = dir
                Vnc.process = pb.start()
                message = ctx.getString(R.string.running)
            }
        }.onFailure { message = ctx.getString(R.string.failed, it.message) }
    }

    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior(rememberTopAppBarState())
    val title = when (page) {
        "about" -> stringResource(R.string.about)
        "edit" -> vms.getOrNull(index)?.get("name").orEmpty().ifEmpty { stringResource(R.string.new_vm) }
        else -> folder.ifEmpty { "QEmulator" }
    }
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            LargeTopAppBar(
                title = { Text(title, fontWeight = FontWeight.Black, maxLines = 1, fontSize = (46 - 24 * scroll.state.collapsedFraction).sp) },
                expandedHeight = 140.dp,
                navigationIcon = { if (page != "home") IconButton({ page = "home" }) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, null) } },
                actions = {
                    if (page == "home" && folder != "") IconButton({
                        vms.indices.forEach { if (vms[it]["folder"] == folder) vms[it] = vms[it] + ("folder" to "") }
                        folders.remove(folder); folder = ""; save(); saveFolders()
                    }) { Icon(Icons.Rounded.Delete, null) }
                    if (page == "home") IconButton({ page = "about" }) { Icon(Icons.Rounded.Info, null) }
                    if (page == "edit") {
                        IconButton({ page = "home"; vms.removeAt(index); save() }) { Icon(Icons.Rounded.Delete, null) }
                        FilledIconButton({ vms.getOrNull(index)?.let { start(it) } }) { Icon(Icons.Rounded.PlayArrow, null) }
                    }
                },
                scrollBehavior = scroll
            )
        },
        floatingActionButton = {
            if (page == "home") Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val bouncy = spring<Float>(dampingRatio = 0.55f, stiffness = 500f)
                AnimatedVisibility(menu, enter = scaleIn(bouncy) + fadeIn(), exit = scaleOut() + fadeOut()) {
                    Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        ExtendedFloatingActionButton({ menu = false; newName = ""; ask = true }, shape = CircleShape) { Text("New Folder") }
                        ExtendedFloatingActionButton({
                            menu = false; vms.add(defaults + ("folder" to folder)); save(); index = vms.lastIndex; page = "edit"
                        }, shape = CircleShape) { Text("New VM") }
                    }
                }
                val corner by animateDpAsState(if (menu) 28.dp else 16.dp, label = "corner")
                val angle by animateFloatAsState(if (menu) 45f else 0f, bouncy, label = "angle")
                FloatingActionButton({ menu = !menu }, shape = RoundedCornerShape(corner)) {
                    Icon(Icons.Rounded.Add, null, Modifier.rotate(angle))
                }
            }
        }
    ) { pad ->
        if (ask) AlertDialog({ ask = false },
            title = { Text("New Folder") },
            text = { OutlinedTextField(newName, { newName = it.replace("|", "") }, singleLine = true) },
            confirmButton = { Button({
                val n = newName.trim()
                if (n.isNotEmpty() && n !in folders) { folders.add(n); saveFolders() }
                ask = false
            }) { Text("OK") } })
        AnimatedContent(page, transitionSpec = {
            val dir = if (targetState == "home") -1 else 1
            (slideInHorizontally(spring(0.8f, 380f)) { it / 3 * dir } + fadeIn()) togetherWith
                (slideOutHorizontally { -it / 4 * dir } + fadeOut())
        }, label = "page") { shown ->
            Column(
                Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                if (message.isNotEmpty()) Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp)) {
                        Text(message)
                        Row {
                            TextButton({ runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("vnc://127.0.0.1:5900"))) } }) { Text(stringResource(R.string.open_vnc)) }
                            TextButton({ Vnc.process?.destroy(); message = "" }) { Text(stringResource(R.string.stop)) }
                        }
                    }
                }
                when (shown) {
                    "about" -> About()
                    "edit" -> vms.getOrNull(index)?.let { vm ->
                        Editor(vm, folders) { k, v -> if (index in vms.indices) { vms[index] = vms[index] + (k to v); save() } }
                    }
                    else -> {
                        if (folder == "") folders.forEach { f ->
                            Card({ folder = f }, Modifier.fillMaxWidth(), shape = CircleShape,
                                colors = CardDefaults.cardColors(MaterialTheme.colorScheme.tertiaryContainer)) {
                                Text("\uD83D\uDCC1  $f", Modifier.padding(24.dp), style = MaterialTheme.typography.titleLarge)
                            }
                        }
                        if (vms.isEmpty() && folders.isEmpty()) Column(Modifier.fillMaxWidth().padding(top = 64.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Surface(shape = MaterialShapes.Cookie9Sided.toShape(), color = MaterialTheme.colorScheme.primaryContainer) {
                                Icon(Icons.Rounded.Add, null, Modifier.padding(40.dp).size(64.dp))
                            }
                            Text(stringResource(R.string.add_hint), Modifier.padding(24.dp), textAlign = TextAlign.Center)
                        }
                        val c = MaterialTheme.colorScheme
                        vms.forEachIndexed { i, vm ->
                            if (vm["folder"] == folder) ElevatedCard({ index = i; page = "edit" }, Modifier.fillMaxWidth(), shape = RoundedCornerShape(40.dp)) {
                                Box(Modifier.padding(10.dp).fillMaxWidth().height(160.dp)
                                    .background(Brush.linearGradient(listOf(c.primary, c.tertiary)), RoundedCornerShape(32.dp))) {
                                    Text("${vm["ram"]} MB", Modifier.align(Alignment.Center), color = c.onPrimary,
                                        style = MaterialTheme.typography.displayMedium, fontWeight = FontWeight.Black)
                                    Surface({ start(vm) }, Modifier.align(Alignment.BottomEnd).padding(12.dp).size(72.dp),
                                        shape = MaterialShapes.Cookie9Sided.toShape(), color = c.onPrimary) {
                                        Box(contentAlignment = Alignment.Center) { Icon(Icons.Rounded.PlayArrow, null, Modifier.size(36.dp), tint = c.primary) }
                                    }
                                }
                                Column(Modifier.padding(24.dp, 4.dp, 24.dp, 20.dp)) {
                                    Text(vm["name"]!!.ifEmpty { stringResource(R.string.new_vm) }, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                                    Text("x86_64 · ${vm["cores"]} core · ${vm["display"]}")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Editor(vm: Map<String, String>, folders: List<String>, set: (String, String) -> Unit) {
    val ctx = LocalContext.current
    var target by remember { mutableStateOf("cdrom") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            busy = true
            val key = target
            thread {
                val result = runCatching {
                    var name = "$key.img"
                    ctx.contentResolver.query(uri, null, null, null, null)?.use {
                        if (it.moveToFirst()) name = it.getString(it.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME))
                    }
                    val out = File(ctx.filesDir, name)
                    ctx.contentResolver.openInputStream(uri)!!.use { i -> out.outputStream().use { i.copyTo(it) } }
                    out.absolutePath
                }
                Handler(Looper.getMainLooper()).post {
                    busy = false
                    result.onSuccess { set(key, it) }.onFailure { error = ctx.getString(R.string.failed, it.message) }
                }
            }
        }
    }
    OutlinedTextField(vm["name"]!!, { set("name", it) }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.name)) })
    Picker("Folder", vm["folder"]!!.ifEmpty { "-" }, (listOf("-") + folders).joinToString("|") + "|") { set("folder", if (it == "-") "" else it) }
    Picker(stringResource(R.string.display), vm["display"]!!, "SDL VNC") { set("display", it) }
    Section(R.string.system)
    Picker(stringResource(R.string.arch), "x86_64", "x86_64") {}
    Picker(stringResource(R.string.machine), vm["machine"]!!, "pc q35 isapc") { set("machine", it) }
    Picker("CPU", vm["cpu"]!!, "qemu64 qemu32 max Nehalem pentium3 486") { set("cpu", it) }
    Picker(stringResource(R.string.cores), vm["cores"]!!, "1 2 4 8") { set("cores", it) }
    val ram = vm["ram"]!!.toIntOrNull() ?: 1024
    Text("RAM: $ram MB")
    Slider(ram.toFloat(), { set("ram", ((it / 128).roundToInt() * 128).toString()) }, valueRange = 128f..4096f, steps = 30)
    Section(R.string.hardware)
    Picker("VGA", vm["vga"]!!, "std cirrus vmware virtio") { set("vga", it) }
    Picker(stringResource(R.string.sound), vm["sound"]!!, "none AC97 sb16 ES1370") { set("sound", it) }
    Picker(stringResource(R.string.net), vm["net"]!!, "user rtl8139 virtio-net-pci none") { set("net", it) }
    Section(R.string.storage)
    if (busy) { Text(stringResource(R.string.copying)); LinearProgressIndicator(Modifier.fillMaxWidth()) }
    if (error.isNotEmpty()) Text(error, color = MaterialTheme.colorScheme.error)
    Picker(stringResource(R.string.boot), vm["boot"]!!, "c d a") { set("boot", it) }
    for ((key, label) in listOf("hda" to "Hard disk A", "hdb" to "Hard disk B", "cdrom" to "CD-ROM", "fda" to "Floppy")) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(label, style = MaterialTheme.typography.titleMedium)
                Text(vm[key]!!.substringAfterLast('/').ifEmpty { stringResource(R.string.empty) })
            }
            TextButton({ target = key; picker.launch(arrayOf("*/*")) }, enabled = !busy) { Text(stringResource(R.string.pick)) }
            TextButton({ set(key, "") }) { Text(stringResource(R.string.eject)) }
        }
    }
    OutlinedTextField(vm["extra"]!!, { set("extra", it) }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.extra)) })
}

@Composable
fun About() {
    val ctx = LocalContext.current
    fun open(url: String) { runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } }
    Text(stringResource(R.string.desc))
    Section(R.string.features)
    Text(stringResource(R.string.feat))
    Section(R.string.versions)
    Text("QEmulator 0.2\nQEMU 11.2.0 (SDL), Termux build (VNC)\nSDL 2.30.11")
    Section(R.string.license)
    Text("GPL-2.0 (QEMU) · zlib (SDL2)")
    HorizontalDivider()
    FilledTonalButton({ open("https://github.com/s0meoned") }, Modifier.fillMaxWidth()) { Text("Author: s0meoned (GitHub)") }
    FilledTonalButton({ open("https://t.me/AndroidManifestXML") }, Modifier.fillMaxWidth()) { Text("Telegram: AndroidManifestXML") }
}

@Composable
fun Section(title: Int) {
    HorizontalDivider(Modifier.padding(top = 8.dp))
    Text(stringResource(title), style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.primary)
}

@Composable
fun Picker(label: String, value: String, options: String, onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f))
        Box {
            FilledTonalButton({ open = true }) { Text(value); Icon(Icons.Rounded.ArrowDropDown, null) }
            DropdownMenu(open, { open = false }, Modifier.heightIn(max = 280.dp)) {
                for (o in options.split(if ('|' in options) '|' else ' ').filter { it.isNotEmpty() }) DropdownMenuItem({ Text(o) }, { onPick(o); open = false })
            }
        }
    }
}
QEOF
cat > src/main/java/app/qemulator/QemuSdlActivity.java <<'QEOF'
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
QEOF
python3 - <<'PY'
p = ".github/workflows/qemu.yml"
s = open(p).read()
if "RenderSetLogicalSize" not in s:
    line = r"          sed -i 's/^\( *\)SDL_RenderCopy(scon->real_renderer/SDL_RenderSetLogicalSize(scon->real_renderer, surface_width(scon->surface), surface_height(scon->surface));\nSDL_RenderClear(scon->real_renderer);\n&/' ui/sdl2-2d.c && grep -q RenderSetLogicalSize ui/sdl2-2d.c" + "\n"
    assert "          ./configure" in s
    open(p, "w").write(s.replace("          ./configure", line + "          ./configure", 1))
p = ".github/workflows/build.yml"
s = open(p).read()
if "workflow_run" not in s:
    assert "on: [push, workflow_dispatch]" in s
    open(p, "w").write(s.replace("on: [push, workflow_dispatch]", "on:\n  push:\n  workflow_dispatch:\n  workflow_run:\n    workflows: [Build QEMU]\n    types: [completed]"))
PY
git add -A src .github/workflows
git commit -m "fix 0.3"
git push
