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
