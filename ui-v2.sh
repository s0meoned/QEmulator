#!/usr/bin/env bash
set -e
git pull --rebase
mkdir -p src/main/res/drawable src/main/res/values src/main/res/values-in
cat > src/main/java/MainActivity.kt <<'QEOF'
@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
package app.qemulator

import android.content.*
import android.net.Uri
import android.os.*
import java.lang.Process
import android.provider.OpenableColumns
import androidx.activity.*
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

val defaults = mapOf("name" to "", "display" to "SDL", "machine" to "pc", "cpu" to "qemu64", "cores" to "2", "ram" to "1024",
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
    var message by remember { mutableStateOf("") }
    BackHandler(page != "home") { page = "home" }

    fun start(vm: Map<String, String>) {
        runCatching {
            copyAssets(ctx, "pc-bios")
            val a = args(vm) + listOf("-L", File(ctx.filesDir, "pc-bios").path)
            if (vm["display"] == "SDL") {
                val all = a + listOf("-display", "sdl", "-usb", "-device", "usb-tablet")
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
        else -> "QEmulator"
    }
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            LargeTopAppBar(
                title = { Text(title, fontWeight = FontWeight.Bold) },
                navigationIcon = { if (page != "home") IconButton({ page = "home" }) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, null) } },
                actions = {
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
            if (page == "home") LargeFloatingActionButton({
                vms.add(defaults); save(); index = vms.lastIndex; page = "edit"
            }) { Icon(Icons.Rounded.Add, null, Modifier.size(36.dp)) }
        }
    ) { pad ->
        key(page) {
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
                when (page) {
                    "about" -> About()
                    "edit" -> vms.getOrNull(index)?.let { vm ->
                        Editor(vm) { k, v -> if (index in vms.indices) { vms[index] = vms[index] + (k to v); save() } }
                    }
                    else -> {
                        if (vms.isEmpty()) Column(Modifier.fillMaxWidth().padding(top = 64.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Surface(shape = MaterialShapes.Cookie9Sided.toShape(), color = MaterialTheme.colorScheme.primaryContainer) {
                                Icon(Icons.Rounded.Add, null, Modifier.padding(40.dp).size(64.dp))
                            }
                            Text(stringResource(R.string.add_hint), Modifier.padding(24.dp), textAlign = TextAlign.Center)
                        }
                        vms.forEachIndexed { i, vm ->
                            ElevatedCard({ index = i; page = "edit" }, Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge) {
                                Row(Modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text(vm["name"]!!.ifEmpty { stringResource(R.string.new_vm) }, style = MaterialTheme.typography.titleLarge)
                                        Text("x86_64 · ${vm["ram"]} MB · ${vm["display"]}")
                                    }
                                    FilledIconButton({ start(vm) }, Modifier.size(56.dp)) { Icon(Icons.Rounded.PlayArrow, null) }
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
fun Editor(vm: Map<String, String>, set: (String, String) -> Unit) {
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
                for (o in options.split(" ")) DropdownMenuItem({ Text(o) }, { onPick(o); open = false })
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
QEOF
cat > src/main/res/drawable/ic_more.xml <<'QEOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFF" android:pathData="M12,8c1.1,0 2,-0.9 2,-2s-0.9,-2 -2,-2 -2,0.9 -2,2 0.9,2 2,2zM12,10c-1.1,0 -2,0.9 -2,2s0.9,2 2,2 2,-0.9 2,-2 -0.9,-2 -2,-2zM12,16c-1.1,0 -2,0.9 -2,2s0.9,2 2,2 2,-0.9 2,-2 -0.9,-2 -2,-2z"/>
</vector>
QEOF
cat > src/main/res/values/strings.xml <<'QEOF'
<resources>
    <string name="add_hint">No VM yet. Tap + to add one.</string>
    <string name="new_vm">New VM</string>
    <string name="name">Name</string>
    <string name="about">About</string>
    <string name="desc">QEmulator is a PC emulator for Android powered by QEMU. Run old or lightweight x86 systems right on your phone.</string>
    <string name="features">Features</string>
    <string name="feat">• x86_64, compatible with 32/16-bit\n• Multiple VMs\n• SDL and VNC display\n• Material 3 Expressive</string>
    <string name="versions">Versions</string>
    <string name="license">License</string>
    <string name="display">Display mode</string>
    <string name="system">System</string>
    <string name="hardware">Hardware</string>
    <string name="storage">Storage</string>
    <string name="arch">Architecture</string>
    <string name="machine">Machine</string>
    <string name="cores">Cores</string>
    <string name="sound">Sound</string>
    <string name="net">Network</string>
    <string name="boot">Boot from</string>
    <string name="extra">Extra parameters</string>
    <string name="pick">Choose</string>
    <string name="eject">Eject</string>
    <string name="empty">Empty</string>
    <string name="copying">Copying file…</string>
    <string name="failed">Failed: %s</string>
    <string name="running">VNC at 127.0.0.1:5900</string>
    <string name="open_vnc">Open VNC</string>
    <string name="stop">Stop</string>
    <string name="keyboard">Keyboard</string>
    <string name="rotate">Rotate screen</string>
    <string name="poweroff">Power off</string>
</resources>
QEOF
cat > src/main/res/values-in/strings.xml <<'QEOF'
<resources>
    <string name="add_hint">Belum ada VM. Pencet + buat nambah VM baru.</string>
    <string name="new_vm">VM Baru</string>
    <string name="name">Nama</string>
    <string name="about">Tentang</string>
    <string name="desc">QEmulator adalah emulator PC untuk Android bertenaga QEMU. Jalankan sistem x86 lawas atau ringan langsung di HP kamu.</string>
    <string name="features">Fitur</string>
    <string name="feat">• x86_64, kompatibel 32/16-bit\n• Banyak VM\n• Tampilan SDL dan VNC\n• Material 3 Expressive</string>
    <string name="versions">Versi</string>
    <string name="license">Lisensi</string>
    <string name="display">Mode tampilan</string>
    <string name="system">Sistem</string>
    <string name="hardware">Perangkat keras</string>
    <string name="storage">Penyimpanan</string>
    <string name="arch">Arsitektur</string>
    <string name="machine">Mesin</string>
    <string name="cores">Core</string>
    <string name="sound">Suara</string>
    <string name="net">Jaringan</string>
    <string name="boot">Boot dari</string>
    <string name="extra">Parameter tambahan</string>
    <string name="pick">Pilih</string>
    <string name="eject">Lepas</string>
    <string name="empty">Kosong</string>
    <string name="copying">Menyalin file…</string>
    <string name="failed">Gagal: %s</string>
    <string name="running">VNC di 127.0.0.1:5900</string>
    <string name="open_vnc">Buka VNC</string>
    <string name="stop">Stop</string>
    <string name="keyboard">Keyboard</string>
    <string name="rotate">Putar layar</string>
    <string name="poweroff">Matikan</string>
</resources>
QEOF
grep -q material-icons build.gradle.kts || sed -i '/material3:material3/a\    implementation("androidx.compose.material:material-icons-core:1.7.8")' build.gradle.kts
[ -f debug.keystore ] || keytool -genkeypair -keystore debug.keystore -storepass android -keypass android -alias androiddebugkey -keyalg RSA -validity 10000 -dname CN=Android
grep -q debug.keystore build.gradle.kts || sed -i '/buildFeatures { compose = true }/a\    signingConfigs { getByName("debug") { storeFile = file("debug.keystore") } }' build.gradle.kts
git add -f debug.keystore
git add -A src build.gradle.kts
git commit -m "UI 0.2"
git push
