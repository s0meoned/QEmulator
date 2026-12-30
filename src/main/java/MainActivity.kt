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

val defaults = mapOf(
    "name" to "VM Baru", "arch" to "x86_64", "machine" to "pc", "cpu" to "qemu64",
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
    var status by remember { mutableStateOf("Siap") }
    var process by remember { mutableStateOf<Process?>(null) }
    var target by remember { mutableStateOf("hda") }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            status = "Menyalin file..."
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
                    result.onSuccess { set(key, it); status = "File masuk" }
                        .onFailure { status = "Gagal: ${it.message}" }
                }
            }
        }
    }
    fun start() {
        val dir = ctx.applicationInfo.nativeLibraryDir
        val bin = File(dir, "libqemu-system-${vm["arch"]}.so")
        if (!bin.exists()) { status = "Engine QEMU belum dimasukkan ke APK"; return }
        runCatching {
            copyAssets(ctx, "pc-bios")
            val pb = ProcessBuilder(listOf(bin.path, "-L", File(ctx.filesDir, "pc-bios").path) + args(vm))
                .redirectErrorStream(true).redirectOutput(File(ctx.filesDir, "qemu.log"))
            pb.environment()["LD_LIBRARY_PATH"] = dir
            process = pb.start()
            status = "Menjalankan..."
            val p = process!!
            Handler(Looper.getMainLooper()).postDelayed({
                status = if (p.isAlive) "Jalan, VNC di 127.0.0.1:5900"
                else "QEMU berhenti: " + File(ctx.filesDir, "qemu.log").readText().takeLast(600)
            }, 2000)
        }.onFailure { status = "Gagal: ${it.message}" }
    }

    Scaffold(topBar = { LargeTopAppBar(title = { Text("QEmulator") }) }) { pad ->
        Column(
            Modifier.padding(pad).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Field("Nama", vm["name"]!!) { set("name", it) }
            Choice("Arsitektur", vm["arch"]!!, "x86_64 i386") { set("arch", it) }
            Choice("Mesin", vm["machine"]!!, "pc q35 isapc") { set("machine", it) }
            Choice("CPU", vm["cpu"]!!, "qemu64 qemu32 max Nehalem pentium3 486") { set("cpu", it) }
            Choice("Core", vm["cores"]!!, "1 2 4 8") { set("cores", it) }
            Choice("RAM (MB)", vm["ram"]!!, "128 512 1024 2048 4096") { set("ram", it) }
            Choice("VGA", vm["vga"]!!, "std cirrus vmware virtio") { set("vga", it) }
            Choice("Suara", vm["sound"]!!, "none AC97 sb16 ES1370") { set("sound", it) }
            Choice("Jaringan", vm["net"]!!, "user rtl8139 virtio-net-pci none") { set("net", it) }
            Choice("Boot (c=HDD, d=CD, a=floppy)", vm["boot"]!!, "c d a") { set("boot", it) }
            for ((k, label) in listOf("hda" to "Hard disk A", "hdb" to "Hard disk B", "cdrom" to "CD-ROM", "fda" to "Floppy")) {
                OutlinedCard(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp)) {
                        Text(label, style = MaterialTheme.typography.titleMedium)
                        Text(vm[k]!!.substringAfterLast('/').ifEmpty { "Kosong" })
                        Row {
                            TextButton({ target = k; picker.launch(arrayOf("*/*")) }) { Text("Pilih") }
                            TextButton({ set(k, "") }) { Text("Lepas") }
                        }
                    }
                }
            }
            Field("Parameter tambahan", vm["extra"]!!) { set("extra", it) }
            Text(status, color = MaterialTheme.colorScheme.primary)
            Button({ if (process?.isAlive != true) start() }, Modifier.fillMaxWidth().height(56.dp)) { Text("Start") }
            FilledTonalButton({ process?.destroy(); status = "Berhenti" }, Modifier.fillMaxWidth()) { Text("Stop") }
            OutlinedButton({
                runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("vnc://127.0.0.1:5900"))) }
                    .onFailure { status = "Install aplikasi VNC viewer dulu" }
            }, Modifier.fillMaxWidth()) { Text("Buka VNC") }
        }
    }
}

@Composable
fun Field(label: String, value: String, onChange: (String) -> Unit) =
    OutlinedTextField(value, onChange, Modifier.fillMaxWidth(), label = { Text(label) })

@Composable
fun Choice(label: String, value: String, options: String, onPick: (String) -> Unit) {
    Column {
        Text(label, style = MaterialTheme.typography.labelLarge)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (o in options.split(" ")) FilterChip(o == value, { onPick(o) }, { Text(o) })
        }
    }
}
