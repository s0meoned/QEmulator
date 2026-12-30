#!/usr/bin/env bash
set -e
git pull --rebase
mkdir -p src/main/java src/main/res/values src/main/res/values-in
cat > src/main/res/values/strings.xml <<'QEOF'
<resources>
    <string name="name">Name</string>
    <string name="new_vm">New VM</string>
    <string name="display">Display mode</string>
    <string name="system">System</string>
    <string name="hardware">Hardware</string>
    <string name="storage">Storage</string>
    <string name="advanced">Advanced</string>
    <string name="arch">Architecture</string>
    <string name="machine">Machine</string>
    <string name="cores">Cores</string>
    <string name="sound">Sound</string>
    <string name="net">Network</string>
    <string name="boot">Boot from</string>
    <string name="hda">Hard disk A</string>
    <string name="hdb">Hard disk B</string>
    <string name="fda">Floppy</string>
    <string name="extra">Extra parameters</string>
    <string name="pick">Choose</string>
    <string name="eject">Eject</string>
    <string name="empty">Empty</string>
    <string name="open_vnc">Open VNC</string>
    <string name="copying">Copying file, please wait…</string>
    <string name="copied">File added: %s</string>
    <string name="failed">Failed: %s</string>
    <string name="starting">Starting…</string>
    <string name="running">Running, VNC at 127.0.0.1:5900</string>
    <string name="exited">QEMU stopped: %s</string>
    <string name="stopped">Stopped</string>
    <string name="no_engine">QEMU engine is missing</string>
    <string name="no_sdl">SDL is not available yet, choose VNC</string>
    <string name="no_vnc">Install a VNC viewer first</string>
</resources>
QEOF
cat > src/main/res/values-in/strings.xml <<'QEOF'
<resources>
    <string name="name">Nama</string>
    <string name="new_vm">VM Baru</string>
    <string name="display">Mode tampilan</string>
    <string name="system">Sistem</string>
    <string name="hardware">Perangkat keras</string>
    <string name="storage">Penyimpanan</string>
    <string name="advanced">Lanjutan</string>
    <string name="arch">Arsitektur</string>
    <string name="machine">Mesin</string>
    <string name="cores">Core</string>
    <string name="sound">Suara</string>
    <string name="net">Jaringan</string>
    <string name="boot">Boot dari</string>
    <string name="hda">Hard disk A</string>
    <string name="hdb">Hard disk B</string>
    <string name="fda">Floppy</string>
    <string name="extra">Parameter tambahan</string>
    <string name="pick">Pilih</string>
    <string name="eject">Lepas</string>
    <string name="empty">Kosong</string>
    <string name="open_vnc">Buka VNC</string>
    <string name="copying">Menyalin file, tunggu sebentar…</string>
    <string name="copied">File masuk: %s</string>
    <string name="failed">Gagal: %s</string>
    <string name="starting">Menjalankan…</string>
    <string name="running">Jalan, VNC di 127.0.0.1:5900</string>
    <string name="exited">QEMU berhenti: %s</string>
    <string name="stopped">Berhenti</string>
    <string name="no_engine">Engine QEMU tidak ada</string>
    <string name="no_sdl">SDL belum tersedia, pilih VNC</string>
    <string name="no_vnc">Install aplikasi VNC viewer dulu</string>
</resources>
QEOF
cat > src/main/java/MainActivity.kt <<'QEOF'
@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
package app.qemulator

import android.content.*
import android.net.Uri
import android.os.*
import java.lang.Process
import android.provider.OpenableColumns
import androidx.activity.*
import androidx.activity.compose.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import java.io.File
import org.json.JSONObject
import kotlin.concurrent.thread

import androidx.compose.animation.*
import androidx.compose.foundation.basicMarquee
import androidx.compose.ui.Alignment
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.stringResource
import kotlin.math.roundToInt

val defaults = mapOf(
    "name" to "", "display" to "VNC", "arch" to "x86_64", "machine" to "pc", "cpu" to "qemu64",
    "cores" to "2", "ram" to "1024", "vga" to "std", "sound" to "none", "net" to "user",
    "boot" to "c", "hda" to "", "hdb" to "", "cdrom" to "", "fda" to "", "extra" to ""
)

fun copyAssets(ctx: Context, path: String) {
    val kids = ctx.assets.list(path).orEmpty()
    val out = File(ctx.filesDir, path)
    if (kids.isEmpty()) ctx.assets.open(path).use { i -> out.outputStream().use { i.copyTo(it) } }
    else { out.mkdirs(); kids.forEach { copyAssets(ctx, "$path/$it") } }
}

fun args(v: Map<String, String>): List<String> {
    fun g(k: String) = v[k].orEmpty()
    val a = mutableListOf("-M", g("machine"), "-cpu", g("cpu"), "-smp", g("cores"),
        "-m", g("ram"), "-vga", g("vga"), "-boot", g("boot"), "-vnc", "127.0.0.1:0")
    for (d in listOf("hda", "hdb", "cdrom", "fda")) if (g(d).isNotBlank()) a += listOf("-$d", g(d))
    a += if (g("net") == "none") listOf("-nic", "none") else listOf("-nic", "user,model=${g("net").replace("user", "e1000")}")
    if (g("sound") != "none") a += listOf("-device", g("sound"))
    a += g("extra").split(" ").filter { it.isNotBlank() }
    return a
}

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
    var vm by remember {
        val j = JSONObject(prefs.getString("cfg", "{}")!!)
        mutableStateOf(defaults.mapValues { j.optString(it.key, it.value) })
    }
    fun set(k: String, v: String) {
        vm = vm + (k to v)
        prefs.edit().putString("cfg", JSONObject(vm).toString()).apply()
    }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var process by remember { mutableStateOf<Process?>(null) }
    var target by remember { mutableStateOf("hda") }
    val main = remember { Handler(Looper.getMainLooper()) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            busy = true
            status = ctx.getString(R.string.copying)
            val key = target
            thread {
                val result = runCatching {
                    var name = "$key.img"
                    ctx.contentResolver.query(uri, null, null, null, null)?.use {
                        if (it.moveToFirst()) name = it.getString(it.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME))
                    }
                    val out = File(ctx.filesDir, name)
                    ctx.contentResolver.openInputStream(uri)!!.use { i -> out.outputStream().use { i.copyTo(it) } }
                    out
                }
                main.post {
                    busy = false
                    result.onSuccess { set(key, it.absolutePath); status = ctx.getString(R.string.copied, it.name) }
                        .onFailure { status = ctx.getString(R.string.failed, it.message) }
                }
            }
        }
    }
    fun start() {
        if (busy || process?.isAlive == true) return
        if (vm["display"] == "SDL") { status = ctx.getString(R.string.no_sdl); return }
        val dir = ctx.applicationInfo.nativeLibraryDir
        val bin = File(dir, "libqemu-system-x86_64.so")
        if (!bin.exists()) { status = ctx.getString(R.string.no_engine); return }
        runCatching {
            copyAssets(ctx, "pc-bios")
            val log = File(ctx.filesDir, "qemu.log")
            val pb = ProcessBuilder(listOf(bin.path, "-L", File(ctx.filesDir, "pc-bios").path) + args(vm))
                .redirectErrorStream(true).redirectOutput(log)
            pb.environment()["LD_LIBRARY_PATH"] = dir
            val p = pb.start()
            process = p
            status = ctx.getString(R.string.starting)
            main.postDelayed({
                if (process === p) status = if (p.isAlive) ctx.getString(R.string.running)
                    else ctx.getString(R.string.exited, log.readText().takeLast(400))
            }, 2000)
        }.onFailure { status = ctx.getString(R.string.failed, it.message) }
    }
    fun stop() {
        process?.destroy()
        process = null
        status = ctx.getString(R.string.stopped)
    }

    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            Column {
                LargeTopAppBar(
                    title = { Text("QEmulator") },
                    actions = {
                        FilledIconButton({ start() }) { Text("\u25B6\uFE0E") }
                        FilledTonalIconButton({ stop() }) { Text("\u25A0") }
                    },
                    scrollBehavior = scroll
                )
                AnimatedVisibility(status.isNotEmpty()) {
                    Surface(color = MaterialTheme.colorScheme.secondaryContainer, modifier = Modifier.fillMaxWidth()) {
                        Column {
                            Text(status.replace('\n', ' '), Modifier.padding(16.dp, 8.dp).basicMarquee(iterations = Int.MAX_VALUE), maxLines = 1)
                            if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                        }
                    }
                }
            }
        }
    ) { pad ->
        Column(
            Modifier.padding(pad).fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Picker(R.string.display, vm["display"]!!, "VNC SDL") { set("display", it) }
            OutlinedTextField(vm["name"]!!, { set("name", it) }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.name)) }, placeholder = { Text(stringResource(R.string.new_vm)) })

            Section(R.string.system)
            Picker(R.string.arch, "x86_64", "x86_64") { set("arch", it) }
            Picker(R.string.machine, vm["machine"]!!, "pc q35 isapc") { set("machine", it) }
            Picker(null, vm["cpu"]!!, "qemu64 qemu32 max Nehalem pentium3 486", "CPU") { set("cpu", it) }
            Picker(R.string.cores, vm["cores"]!!, "1 2 4 8") { set("cores", it) }
            val ram = vm["ram"]!!.toIntOrNull() ?: 1024
            Text("RAM: $ram MB")
            Slider(ram.toFloat(), { set("ram", ((it / 128).roundToInt() * 128).toString()) }, valueRange = 128f..4096f, steps = 30)

            Section(R.string.hardware)
            Picker(null, vm["vga"]!!, "std cirrus vmware virtio", "VGA") { set("vga", it) }
            Picker(R.string.sound, vm["sound"]!!, "none AC97 sb16 ES1370") { set("sound", it) }
            Picker(R.string.net, vm["net"]!!, "user rtl8139 virtio-net-pci none") { set("net", it) }

            Section(R.string.storage)
            Picker(R.string.boot, vm["boot"]!!, "c d a") { set("boot", it) }
            for ((key, label) in listOf("hda" to stringResource(R.string.hda), "hdb" to stringResource(R.string.hdb),
                    "cdrom" to "CD-ROM", "fda" to stringResource(R.string.fda))) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(label, style = MaterialTheme.typography.titleMedium)
                        Text(vm[key]!!.substringAfterLast('/').ifEmpty { stringResource(R.string.empty) })
                    }
                    TextButton({ target = key; picker.launch(arrayOf("*/*")) }, enabled = !busy) { Text(stringResource(R.string.pick)) }
                    TextButton({ set(key, "") }) { Text(stringResource(R.string.eject)) }
                }
            }

            Section(R.string.advanced)
            OutlinedTextField(vm["extra"]!!, { set("extra", it) }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.extra)) })
            Button({
                runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("vnc://127.0.0.1:5900"))) }
                    .onFailure { status = ctx.getString(R.string.no_vnc) }
            }, Modifier.fillMaxWidth().height(56.dp)) { Text(stringResource(R.string.open_vnc)) }
        }
    }
}

@Composable
fun Section(title: Int) {
    HorizontalDivider(Modifier.padding(top = 8.dp))
    Text(stringResource(title), style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.primary)
}

@Composable
fun Picker(label: Int?, value: String, options: String, plain: String = "", onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(if (label != null) stringResource(label) else plain, Modifier.weight(1f))
        Box {
            FilledTonalButton({ open = true }) { Text("$value  \u25BE") }
            DropdownMenu(open, { open = false }, Modifier.heightIn(max = 280.dp)) {
                for (o in options.split(" ")) DropdownMenuItem({ Text(o) }, { onPick(o); open = false })
            }
        }
    }
}
QEOF
git add src
git commit -m 'UI baru'
git push
