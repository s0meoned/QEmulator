#!/usr/bin/env bash
set -e
git pull --rebase
cat > src/main/java/MainActivity.kt <<'QEOF'
@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class, ExperimentalLayoutApi::class)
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
import androidx.compose.material3.ToggleFloatingActionButtonDefaults.animateIcon
import android.app.Activity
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

val defaults = mapOf("name" to "", "folder" to "", "display" to "SDL", "machine" to "pc", "cpu" to "qemu64", "mttcg" to "1", "disk" to "ide", "cache" to "writeback", "tb" to "256", "split" to "0", "hpet" to "1", "acpi" to "1", "avx" to "off", "fdb" to "", "kernel" to "", "initrd" to "", "append" to "", "fwd" to "", "virtio" to "0", "prio" to "0", "aaudio" to "1", "affinity" to "", "ram" to "1024",
    "vga" to "std", "sound" to "none", "net" to "user", "boot" to "d", "hda" to "", "hdb" to "", "cdrom" to "", "fda" to "", "extra" to "")

fun hostCores(v: Map<String, String>) = v["affinity"].orEmpty().split(",").mapNotNull { it.toIntOrNull() }
fun mask(v: Map<String, String>) = hostCores(v).fold(0L) { m, c -> m or (1L shl c) }.toString(16)
object Nav { var folder = "" }

fun args(v: Map<String, String>, sdl: Boolean): List<String> {
    fun g(k: String) = v[k].orEmpty()
    fun esc(k: String) = g(k).replace(",", ",,")
    fun on(k: String) = if (g(k) == "1") "on" else "off"
    val avx = mapOf("AVX" to ",+xsave,+avx", "AVX2" to ",+xsave,+avx,+avx2")[g("avx")].orEmpty()
    val a = mutableListOf("-M", "${g("machine")},hpet=${on("hpet")},acpi=${on("acpi")}", "-cpu", g("cpu") + avx,
        "-smp", hostCores(v).ifEmpty { listOf(0, 1) }.size.toString(), "-m", g("ram"), "-vga", g("vga"), "-boot", g("boot"),
        "-accel", "tcg,thread=${if (g("mttcg") == "1") "multi" else "single"},tb-size=${g("tb")},split-wx=${on("split")}")
    if (g("disk") == "scsi") a += listOf("-device", "lsi53c895a")
    listOf("hda", "hdb").forEachIndexed { i, k ->
        if (g(k).isEmpty()) return@forEachIndexed
        val base = "file=${esc(k)},cache=${g("cache")}"
        a += if (g("disk") == "scsi") listOf("-drive", "$base,if=none,id=$k", "-device", "scsi-hd,drive=$k")
            else listOf("-drive", "$base,if=${g("disk")},index=$i,media=disk")
    }
    if (g("cdrom").isNotEmpty()) a += listOf("-drive", "file=${esc("cdrom")},if=ide,index=2,media=cdrom")
    listOf("fda", "fdb").forEachIndexed { i, k -> if (g(k).isNotEmpty()) a += listOf("-drive", "file=${esc(k)},if=floppy,index=$i,format=raw") }
    if (g("kernel").isNotEmpty()) {
        a += listOf("-kernel", g("kernel"))
        if (g("initrd").isNotEmpty()) a += listOf("-initrd", g("initrd"))
        if (g("append").isNotEmpty()) a += listOf("-append", g("append"))
    }
    val card = if (g("net") == "user") "e1000" else g("net")
    val fwd = g("fwd").split(" ").filter { it.matches(Regex("\\d+:\\d+")) }.joinToString("") { ",hostfwd=tcp:127.0.0.1:${it.substringBefore(':')}-:${it.substringAfter(':')}" }
    a += listOf("-nic", if (card == "none") "none" else "user,model=$card$fwd")
    if (g("virtio") == "1") a += listOf("-device", "virtio-rng-pci", "-device", "virtio-balloon-pci")
    if (g("sound") != "none") {
        a += listOf("-audiodev", "${if (sdl) "sdl" else "none"},id=a0")
        a += if (g("sound") == "intel-hda") listOf("-device", "intel-hda", "-device", "hda-duplex,audiodev=a0")
            else listOf("-device", "${g("sound")},audiodev=a0")
    }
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
    private var resumes by mutableStateOf(0)
    override fun onResume() { super.onResume(); resumes++ }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val page = intent.getStringExtra("page") ?: "home"
        val index = intent.getIntExtra("index", 0)
        setContent {
            val dark = isSystemInDarkTheme()
            val colors = if (Build.VERSION.SDK_INT >= 31) {
                if (dark) dynamicDarkColorScheme(this) else dynamicLightColorScheme(this)
            } else if (dark) darkColorScheme() else lightColorScheme()
            val base = Typography()
            val type = base.copy(headlineMedium = base.headlineMedium.copy(fontSize = 44.sp, lineHeight = 52.sp))
            MaterialExpressiveTheme(colorScheme = colors, motionScheme = MotionScheme.expressive(), typography = type) {
                key(if (page == "home") resumes else 0) { App(page, index) }
            }
        }
    }
}

@Composable
fun App(page: String, index: Int) {
    val ctx = LocalContext.current
    val activity = ctx as Activity
    val prefs = remember { ctx.getSharedPreferences("vm", Context.MODE_PRIVATE) }
    val vms = remember {
        val saved = JSONArray(prefs.getString("vms", "[]"))
        mutableStateListOf<Map<String, String>>().apply {
            for (i in 0 until saved.length()) saved.getJSONObject(i).let { j -> add(defaults.mapValues { j.optString(it.key, it.value) }) }
        }
    }
    val folders = remember {
        val f = JSONArray(prefs.getString("folders", "[]"))
        mutableStateListOf<String>().apply { for (i in 0 until f.length()) add(f.getString(i)) }
    }
    fun save() = prefs.edit().putString("vms", JSONArray(vms.map { JSONObject(it) }).toString())
        .putString("folders", JSONArray(folders.toList()).toString()).apply()
    var folder by remember { mutableStateOf(Nav.folder) }
    fun openFolder(f: String) { folder = f; Nav.folder = f }
    var menu by remember { mutableStateOf(false) }
    var ask by remember { mutableStateOf(false) }
    var newName by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }
    fun go(p: String, i: Int = 0) = activity.startActivity(Intent(activity, MainActivity::class.java).putExtra("page", p).putExtra("index", i))
    BackHandler(menu || (page == "home" && folder != "")) { if (menu) menu = false else openFolder("") }

    fun start(vm: Map<String, String>) {
        runCatching {
            copyAssets(ctx, "pc-bios")
            val a = args(vm, vm["display"] == "SDL") + listOf("-L", File(ctx.filesDir, "pc-bios").path)
            val pinned = hostCores(vm).isNotEmpty()
            if (vm["display"] == "SDL") {
                val i = Intent(ctx, QemuSdlActivity::class.java).putExtra("args", (a + listOf("-display", "sdl")).toTypedArray())
                if (pinned) i.putExtra("mask", mask(vm))
                i.putExtra("prio", vm["prio"] == "1").putExtra("aaudio", vm["aaudio"] == "1")
                ctx.startActivity(i)
            } else {
                Vnc.process?.destroy()
                val dir = ctx.applicationInfo.nativeLibraryDir
                val cmd = (if (pinned) listOf("/system/bin/taskset", mask(vm)) else emptyList()) +
                    "$dir/libqemu-system-x86_64.so" + a + listOf("-vnc", "127.0.0.1:0")
                val pb = ProcessBuilder(cmd).redirectErrorStream(true).redirectOutput(File(ctx.filesDir, "qemu.log"))
                pb.environment()["LD_LIBRARY_PATH"] = dir
                Vnc.process = pb.start()
                message = ctx.getString(R.string.running)
            }
        }.onFailure { message = ctx.getString(R.string.failed, it.message) }
    }

    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            LargeTopAppBar(
                title = {
                    Text(when (page) {
                        "about" -> stringResource(R.string.about)
                        "edit" -> vms.getOrNull(index)?.get("name").orEmpty().ifEmpty { stringResource(R.string.new_vm) }
                        else -> folder.ifEmpty { "QEmulator" }
                    }, fontWeight = FontWeight.Medium, maxLines = 1)
                },
                navigationIcon = {
                    if (page != "home" || folder != "") IconButton({ if (page == "home") openFolder("") else activity.finish() }) {
                        Icon(Icons.AutoMirrored.Rounded.ArrowBack, null)
                    }
                },
                actions = {
                    if (page == "home" && folder != "") IconButton({
                        vms.indices.forEach { if (vms[it]["folder"] == folder) vms[it] = vms[it] + ("folder" to "") }
                        folders.remove(folder); openFolder(""); save()
                    }) { Icon(Icons.Rounded.Delete, null) }
                    if (page == "home") IconButton({ go("about") }) { Icon(Icons.Rounded.Info, null) }
                    if (page == "edit" && index in vms.indices) {
                        IconButton({ vms.removeAt(index); save(); activity.finish() }) { Icon(Icons.Rounded.Delete, null) }
                        FilledIconButton({ start(vms[index]) }, shapes = IconButtonDefaults.shapes()) { Icon(Icons.Rounded.PlayArrow, null) }
                    }
                },
                expandedHeight = 128.dp,
                scrollBehavior = scroll
            )
        },
        floatingActionButton = {
            if (page == "home") FloatingActionButtonMenu(menu, button = {
                ToggleFloatingActionButton(menu, { menu = it }) {
                    Icon(if (checkedProgress > 0.5f) Icons.Rounded.Close else Icons.Rounded.Add, null, Modifier.animateIcon({ checkedProgress }))
                }
            }) {
                FloatingActionButtonMenuItem({
                    menu = false; vms.add(defaults + ("folder" to folder)); save(); go("edit", vms.lastIndex)
                }, icon = { Icon(Icons.Rounded.Add, null) }, text = { Text("New VM") })
                FloatingActionButtonMenuItem({ menu = false; newName = ""; ask = true },
                    icon = { Icon(Icons.Rounded.Menu, null) }, text = { Text("New Folder") })
            }
        }
    ) { pad ->
        if (ask) AlertDialog({ ask = false },
            title = { Text("New Folder") },
            text = { OutlinedTextField(newName, { newName = it.replace("|", "") }, singleLine = true) },
            confirmButton = { Button({
                val n = newName.trim()
                if (n.isNotEmpty() && n !in folders) { folders.add(n); save() }
                ask = false
            }) { Text("OK") } })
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
                    Editor(vm, folders) { k, v -> if (index in vms.indices) { vms[index] = vms[index] + (k to v); save() } }
                }
                else -> {
                    if (folder == "") folders.forEach { f ->
                        Card({ openFolder(f) }, shape = MaterialTheme.shapes.extraLarge) {
                            ListItem({ Text(f) }, supportingContent = { Text("Folder") },
                                colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.tertiaryContainer))
                        }
                    }
                    if (vms.isEmpty() && folders.isEmpty()) Text(stringResource(R.string.add_hint), Modifier.fillMaxWidth().padding(top = 96.dp), textAlign = TextAlign.Center)
                    vms.forEachIndexed { i, vm ->
                        if (vm["folder"] == folder) Card({ go("edit", i) }, shape = MaterialTheme.shapes.extraLarge) {
                            ListItem({ Text(vm["name"]!!.ifEmpty { stringResource(R.string.new_vm) }, style = MaterialTheme.typography.titleLarge) },
                                supportingContent = { Text("x86_64 · ${vm["ram"]} MB · ${vm["display"]}") },
                                trailingContent = {
                                    FilledIconButton({ start(vm) }, modifier = Modifier.size(56.dp), shapes = IconButtonDefaults.shapes()) { Icon(Icons.Rounded.PlayArrow, null) }
                                })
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
    Picker(stringResource(R.string.machine), vm["machine"]!!, "pc q35") { set("machine", it) }
    Picker("CPU", vm["cpu"]!!, "qemu64 qemu32 max 486 pentium pentium2 pentium3 athlon phenom coreduo core2duo Conroe Penryn Nehalem Westmere SandyBridge IvyBridge Haswell Broadwell Skylake-Client EPYC") { set("cpu", it) }
    Text("CPU Affinity")
    val pinned = hostCores(vm)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (c in 0 until Runtime.getRuntime().availableProcessors())
            ToggleButton(c in pinned, { on -> set("affinity", (if (on) pinned + c else pinned - c).sorted().joinToString(",")) }) { Text("CPU $c") }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Checkbox(vm["mttcg"] == "1", { set("mttcg", if (it) "1" else "0") })
        Text("MTTCG (multi-thread TCG)")
    }
    val ram = vm["ram"]!!.toIntOrNull() ?: 1024
    Text("RAM: $ram MB")
    Slider(ram.toFloat(), { set("ram", ((it / 128).roundToInt() * 128).toString()) }, valueRange = 128f..4096f, steps = 30)
    Section(R.string.hardware)
    Picker("VGA", vm["vga"]!!, "std cirrus vmware virtio") { set("vga", it) }
    Picker(stringResource(R.string.sound), vm["sound"]!!, "none AC97 intel-hda sb16 ES1370") { set("sound", it) }
    Picker(stringResource(R.string.net), vm["net"]!!, "e1000 e1000e rtl8139 virtio-net-pci ne2k_pci pcnet i82551 vmxnet3 igb none") { set("net", it) }
    Section(R.string.storage)
    if (busy) { Text(stringResource(R.string.copying)); LinearProgressIndicator(Modifier.fillMaxWidth()) }
    if (error.isNotEmpty()) Text(error, color = MaterialTheme.colorScheme.error)
    Picker(stringResource(R.string.boot), vm["boot"]!!, "c d a") { set("boot", it) }
    for ((key, label) in listOf("hda" to "Hard disk A", "hdb" to "Hard disk B", "cdrom" to "CD-ROM", "fda" to "Floppy A", "fdb" to "Floppy B", "kernel" to "Kernel", "initrd" to "Initrd")) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(label, style = MaterialTheme.typography.titleMedium)
                Text(vm[key]!!.substringAfterLast('/').ifEmpty { stringResource(R.string.empty) })
            }
            TextButton({ target = key; picker.launch(arrayOf("*/*")) }, enabled = !busy) { Text(stringResource(R.string.pick)) }
            TextButton({ set(key, "") }) { Text(stringResource(R.string.eject)) }
        }
    }
    OutlinedTextField(vm["append"]!!, { set("append", it) }, Modifier.fillMaxWidth(), label = { Text("Append (kernel cmdline)") })
    Picker("Disk driver", vm["disk"]!!, "ide scsi virtio") { set("disk", it) }
    Picker("Disk cache", vm["cache"]!!, "writeback writethrough unsafe") { set("cache", it) }
    OutlinedTextField(vm["fwd"]!!, { set("fwd", it) }, Modifier.fillMaxWidth(), label = { Text("Port forward (8080:80 2222:22)") })
    HorizontalDivider()
    Text("Performance", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.primary)
    Picker("AVX", vm["avx"]!!, "off AVX AVX2") { set("avx", it) }
    Picker("JIT cache (MB)", vm["tb"]!!, "32 64 128 256 512 1024") { set("tb", it) }
    for ((key, label) in listOf("prio" to "High priority (big cores)", "split" to "Write XOR Execute (split-wx)",
            "hpet" to "HPET", "acpi" to "ACPI", "virtio" to "VirtIO RNG + Balloon", "aaudio" to "AAudio (SDL)")) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Checkbox(vm[key] == "1", { set(key, if (it) "1" else "0") })
            Text(label)
        }
    }
    FilledTonalButton({
        listOf("machine" to "q35", "cpu" to "max", "ram" to "2048", "vga" to "std", "net" to "virtio-net-pci", "sound" to "AC97",
            "mttcg" to "1", "tb" to "512").forEach { set(it.first, it.second) }
    }, Modifier.fillMaxWidth()) { Text("Preset Android-x86") }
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
    Text("QEmulator 0.5\nQEMU 11.2.0 (SDL), Termux build (VNC)\nSDL 2.30.11")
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
            file.delete();
            java.io.FileDescriptor fd = new FileOutputStream(file, true).getFD();
            Os.dup2(fd, 1);
            Os.dup2(fd, 2);
            Os.setenv("SDL_AUDIODRIVER", getIntent().getBooleanExtra("aaudio", true) ? "aaudio" : "openslES", true);
            log(android.os.Build.MODEL + " Android " + android.os.Build.VERSION.RELEASE);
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
QEOF
sed -i '/audio-drv-list/!s/--enable-sdl /--enable-sdl --audio-drv-list=sdl /' .github/workflows/qemu.yml
grep -q audio-drv-list .github/workflows/qemu.yml
git add -A src .github/workflows
git commit -m "0.5"
git push
