#!/usr/bin/env bash
# Jalankan dari folder repo: bash tambah-engine.sh
set -e
git pull --rebase
cat > fetch_engine.py <<'PY'
import hashlib, os, re, shutil, subprocess, urllib.request
REPO = "https://packages.termux.dev/apt/termux-main/"
index = urllib.request.urlopen(REPO + "dists/stable/main/binary-aarch64/Packages").read().decode()
pkgs = {}
for block in index.split("\n\n"):
    f = dict(re.findall(r"^([\w-]+): (.*)$", block, re.M))
    if "Package" in f: pkgs[f["Package"]] = f
todo, seen = ["qemu-system-x86-64-headless"], set()
assert todo[0] in pkgs, "paket QEMU tidak ditemukan"
os.makedirs("_t/root", exist_ok=True)
while todo:
    name = todo.pop()
    if name in seen or name not in pkgs: continue
    seen.add(name); p = pkgs[name]
    data = urllib.request.urlopen(REPO + p["Filename"]).read()
    assert hashlib.sha256(data).hexdigest() == p["SHA256"], name
    open("_t/p.deb", "wb").write(data)
    subprocess.run(["dpkg-deb", "-x", "_t/p.deb", "_t/root"], check=True)
    todo += [d.split("|")[0].split("(")[0].strip() for d in p.get("Depends", "").split(",") if d.strip()]
prefix = "_t/root/data/data/com.termux/files/usr"
def real(path):
    while os.path.islink(path):
        t = os.readlink(path)
        path = "_t/root" + t if t.startswith("/") else os.path.normpath(os.path.join(os.path.dirname(path), t))
    return path
def safe(n): return n if n.endswith(".so") else n.replace(".so", "_so").replace(".", "_") + ".so"
out = "src/main/jniLibs/arm64-v8a"
os.makedirs(out, exist_ok=True)
queue, done = [("qemu-system-x86_64", prefix + "/bin/qemu-system-x86_64", "libqemu-system-x86_64.so")], set()
while queue:
    name, src, new = queue.pop()
    if name in done: continue
    done.add(name)
    dst = f"{out}/{new}"
    shutil.copyfile(real(src), dst)
    needed = subprocess.check_output(["patchelf", "--print-needed", dst], text=True).split()
    for n in needed:
        lib = f"{prefix}/lib/{n}"
        if os.path.lexists(lib):
            queue.append((n, lib, safe(n)))
            if safe(n) != n: subprocess.run(["patchelf", "--replace-needed", n, safe(n), dst], check=True)
    if new != "libqemu-system-x86_64.so": subprocess.run(["patchelf", "--set-soname", new, dst], check=True)
bios = "src/main/assets/pc-bios"
for d, _, files in os.walk(prefix + "/share/qemu"):
    for f in files:
        src = real(os.path.join(d, f))
        if not os.path.isfile(src) or re.search(r"aarch64|arm-|riscv|ppc|s390|loongarch|hppa|sparc", f): continue
        to = os.path.join(bios, os.path.relpath(d, prefix + "/share/qemu"))
        os.makedirs(to, exist_ok=True); shutil.copyfile(src, os.path.join(to, f))
shutil.rmtree("_t")
print("Engine OK:", len(done), "file")
PY
python3 - <<'PY'
def patch(path, old, new):
    s = open(path).read()
    if new in s: return
    assert old in s, f"gagal patch {path}: {old}"
    open(path, "w").write(s.replace(old, new, 1))
w = ".github/workflows/build.yml"
patch(w, "      - run: gradle assembleDebug", "      - run: sudo apt-get update && sudo apt-get install -y patchelf\n      - run: python3 fetch_engine.py\n      - run: gradle assembleDebug")
k = "src/main/java/MainActivity.kt"
patch(k, '"x86_64 i386"', '"x86_64"')
patch(k, "fun args(", '''fun copyAssets(ctx: Context, path: String) {
    val kids = ctx.assets.list(path).orEmpty()
    val out = File(ctx.filesDir, path)
    if (kids.isEmpty()) ctx.assets.open(path).use { i -> out.outputStream().use { i.copyTo(it) } }
    else { out.mkdirs(); kids.forEach { copyAssets(ctx, "$path/$it") } }
}

fun args(''')
patch(k, 'val pb = ProcessBuilder(listOf(bin.path) + args(vm))', 'copyAssets(ctx, "pc-bios")\n            val pb = ProcessBuilder(listOf(bin.path, "-L", File(ctx.filesDir, "pc-bios").path) + args(vm))')
patch(k, 'status = "Jalan, VNC di 127.0.0.1:5900"', '''status = "Menjalankan..."
            val p = process!!
            Handler(Looper.getMainLooper()).postDelayed({
                status = if (p.isAlive) "Jalan, VNC di 127.0.0.1:5900"
                else "QEMU berhenti: " + File(ctx.filesDir, "qemu.log").readText().takeLast(600)
            }, 2000)''')
PY
git add fetch_engine.py .github/workflows/build.yml src/main/java/MainActivity.kt
git commit -m "tambah engine QEMU x86_64"
git push
