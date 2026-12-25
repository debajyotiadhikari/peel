#!/usr/bin/env python3
"""
Bundles ffmpeg, ffprobe, cwebp, all transitive Homebrew Mach-O dylibs, and
standalone Perl exiftool directly inside Peel.app/Contents/Resources/vendor/
so Peel works 100% zero-setup on a brand-new Apple Silicon Mac without Homebrew!
"""
import os
import shutil
import stat
import subprocess
import sys
from collections import deque

if len(sys.argv) != 2:
    sys.exit("usage: bundle_media_deps.py <Peel.app>")

app_dir = os.path.abspath(sys.argv[1])
vendor_dir = os.path.join(app_dir, "Contents", "Resources", "vendor")
bin_dir = os.path.join(vendor_dir, "bin")
lib_dir = os.path.join(vendor_dir, "lib")
exif_dir = os.path.join(vendor_dir, "exiftool")

if os.path.exists(vendor_dir):
    shutil.rmtree(vendor_dir)
os.makedirs(bin_dir, exist_ok=True)
os.makedirs(lib_dir, exist_ok=True)

TOOL_NAMES = ["ffmpeg", "ffprobe", "cwebp"]
EXTRA_RPATH_DIRS = []

def resolve_homebrew_tool(name):
    p = shutil.which(name)
    if p and os.path.exists(p):
        return os.path.realpath(p)
    for prefix in ("/opt/homebrew/bin", "/usr/local/bin"):
        cand = os.path.join(prefix, name)
        if os.path.exists(cand):
            return os.path.realpath(cand)
    sys.exit(f"ERROR: required tool '{name}' not found locally for bundling")

def parse_deps(macho_path):
    out = subprocess.check_output(["otool", "-L", macho_path], text=True, stderr=subprocess.DEVNULL)
    deps = []
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" (")[0]
        if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
            deps.append(dep)
        elif dep.startswith("@rpath/"):
            base = dep.replace("@rpath/", "")
            for root in EXTRA_RPATH_DIRS:
                cand = os.path.join(root, base)
                if os.path.exists(cand):
                    deps.append((dep, os.path.realpath(cand)))
                    break
    return deps

# Collect binaries & resolve transitive dylibs
tool_realpaths = {}
for name in TOOL_NAMES:
    rp = resolve_homebrew_tool(name)
    tool_realpaths[name] = rp
    lib_sibling = os.path.join(os.path.dirname(os.path.dirname(rp)), "lib")
    if os.path.isdir(lib_sibling):
        EXTRA_RPATH_DIRS.append(lib_sibling)
EXTRA_RPATH_DIRS.extend(["/opt/homebrew/lib", "/usr/local/lib"])

copied_libs = {}  # realpath -> dest_filename
queue = deque()

# Copy top-level executables
exec_dests = {}
for name, rp in tool_realpaths.items():
    dest = os.path.join(bin_dir, name)
    shutil.copy2(rp, dest)
    os.chmod(dest, 0o755)
    exec_dests[name] = dest
    queue.append((dest, rp))

# Discover & copy all transitive non-system dylibs
def register_lib(real_path):
    if real_path in copied_libs:
        return copied_libs[real_path]
    fname = os.path.basename(real_path)
    # Disambiguate rare basename collisions
    if fname in copied_libs.values():
        parent_tag = os.path.basename(os.path.dirname(os.path.dirname(real_path)))
        fname = f"{parent_tag}_{fname}"
    dest = os.path.join(lib_dir, fname)
    shutil.copy2(real_path, dest)
    os.chmod(dest, 0o755)
    copied_libs[real_path] = fname
    queue.append((dest, real_path))
    return fname

rewrite_jobs = []
while queue:
    dest_path, orig_real = queue.popleft()
    rewrites = []
    for entry in parse_deps(orig_real):
        if isinstance(entry, tuple):
            dep_str, dep_real = entry
        else:
            dep_str = entry
            dep_real = os.path.realpath(entry)
        if not os.path.exists(dep_real):
            continue
        # Skip self-install-name lines in dylibs (otool -L lists self first)
        if dep_real == orig_real:
            continue
        lib_fname = register_lib(dep_real)
        rewrites.append((dep_str, lib_fname))
    rewrite_jobs.append((dest_path, rewrites))

# Rewrite install_names & inter-library links to @loader_path
for dest_path, rewrites in rewrite_jobs:
    is_lib = dest_path.startswith(lib_dir)
    if is_lib:
        fname = os.path.basename(dest_path)
        subprocess.check_call(["install_name_tool", "-id", f"@loader_path/{fname}", dest_path])
    prefix = "@loader_path" if is_lib else "@loader_path/../lib"
    for old_ref, lib_fname in rewrites:
        new_ref = f"{prefix}/{lib_fname}"
        subprocess.check_call(["install_name_tool", "-change", old_ref, new_ref, dest_path])

# Verify ZERO leftover /opt/homebrew or /usr/local references!
for p in list(exec_dests.values()) + [os.path.join(lib_dir, f) for f in copied_libs.values()]:
    out = subprocess.check_output(["otool", "-L", p], text=True)
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" (")[0]
        if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
            sys.exit(f"ERROR: un-relocated reference '{dep}' inside {p}")

# Bundle standalone pure-Perl ExifTool (runs via macOS built-in /usr/bin/perl!)
exif_bin = shutil.which("exiftool")
if exif_bin:
    exif_cellar = os.path.dirname(os.path.dirname(os.path.realpath(exif_bin)))
    libexec = os.path.join(exif_cellar, "libexec")
    if os.path.isdir(libexec):
        shutil.copytree(libexec, exif_dir)
        wrapper = os.path.join(bin_dir, "exiftool")
        with open(wrapper, "w") as f:
            f.write('#!/bin/sh\n')
            f.write('DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"\n')
            f.write('PERL5LIB="$DIR/../exiftool/lib/perl5" exec /usr/bin/perl "$DIR/../exiftool/bin/exiftool" "$@"\n')
        os.chmod(wrapper, 0o755)
    else:
        print(f"WARN: exiftool libexec not found at {libexec}")

# Ad-hoc sign every bundled dylib & executable (required on Apple Silicon!)
for f in sorted(copied_libs.values()):
    subprocess.check_call(["codesign", "--force", "--sign", "-", os.path.join(lib_dir, f)])
for name in ("ffmpeg", "ffprobe", "cwebp"):
    subprocess.check_call(["codesign", "--force", "--sign", "-", os.path.join(bin_dir, name)])

total_bytes = sum(
    os.path.getsize(os.path.join(r, fn))
    for r, _, files in os.walk(vendor_dir)
    for fn in files
)
print(f"==> Bundled self-contained media engine: {len(copied_libs)} dylibs + ffmpeg/ffprobe/cwebp/exiftool ({total_bytes/1024/1024:.1f} MB uncompressed)")
