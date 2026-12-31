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

val defaults = mapOf("name" to "", "folder" to "", "display" to "SDL", "machine" to "pc", "cpu" to "qemu64", "mttcg" to "1", "affinity" to "", "ram" to "1024",
    "vga" to "std", "sound" to "none", "net" to "user", "boot" to "d", "hda" to "", "hdb" to "", "cdrom" to "", "fda" to "", "extra" to "")

fun hostCores(v: Map<String, String>) = v["affinity"].orEmpty().split(",").mapNotNull { it.toIntOrNull() }
fun mask(v: Map<String, String>) = hostCores(v).fold(0L) { m, c -> m or (1L shl c) }.toString(16)
object Nav { var folder = "" }

fun args(v: Map<String, String>): List<String> {
    fun g(k: String) = v[k].orEmpty()
    val a = mutableListOf("-M", g("machine"), "-cpu", g("cpu"), "-smp", hostCores(v).ifEmpty { listOf(0, 1) }.size.toString(), "-accel", "tcg,thread=${if (g("mttcg") == "1") "multi" else "single"},tb-size=256", "-m", g("ram"), "-vga", g("vga"), "-boot", g("boot"))
    for (d in listOf("hda", "hdb", "cdrom", "fda")) if (g(d).isNotBlank()) a += listOf("-$d", g(d))
    a += if (g("net") == "none") listOf("-nic", "none") else listOf("-nic", "user,model=${g("net").replace("user", "e1000")}")
    if (g("sound") != "none") a += listOf("-audiodev", "none,id=a0", "-device", "${g("sound")},audiodev=a0")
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
            val a = args(vm) + listOf("-L", File(ctx.filesDir, "pc-bios").path)
            val pinned = hostCores(vm).isNotEmpty()
            if (vm["display"] == "SDL") {
                val i = Intent(ctx, QemuSdlActivity::class.java).putExtra("args", (a + listOf("-display", "sdl")).toTypedArray())
                if (pinned) i.putExtra("mask", mask(vm))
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
                    }, fontWeight = FontWeight.Black, maxLines = 1)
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
    Picker("CPU", vm["cpu"]!!, "qemu64 qemu32 max Nehalem pentium3 486") { set("cpu", it) }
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
