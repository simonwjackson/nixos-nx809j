"""nx809j-npu-status: is the NPU usable, for the user who runs it?

Checks the CDSP (remoteproc), its FastRPC nodes, cdsprpcd, the QNN runtime
(../modules/qnn.nix) and npud (../modules/npud.nix), and sends npud a PING.
Exits 1 when a check fails. Replaces fastrpc-healthcheck's summary, which
looks for the firmware in /lib/firmware and so calls the CDSP "Offline".
"""
import glob
import grp
import os
import pwd
import socket
import struct
import subprocess
import sys

SW = "/run/current-system/sw"
QNN = f"{SW}/lib/qnn"
failed = False
tty = sys.stdout.isatty()


def line(state, what, detail=""):
    global failed
    mark = {"ok": "ok", "fail": "FAIL", "off": "--"}[state]
    if state == "fail":
        failed = True
    if tty:
        colour = {"ok": "32", "fail": "31", "off": "90"}[state]
        mark = f"\033[{colour}m{mark:>4}\033[0m"
    else:
        mark = f"{mark:>4}"
    print(f"[{mark}] {what}" + (f": {detail}" if detail else ""))


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return None


def unit_active(unit):
    r = subprocess.run(["systemctl", "is-active", unit], capture_output=True, text=True)
    return r.stdout.strip()


def unit_enabled(unit):
    r = subprocess.run(["systemctl", "is-enabled", unit], capture_output=True, text=True)
    return r.returncode == 0


def check_cdsp():
    for rp in sorted(glob.glob("/sys/class/remoteproc/remoteproc*")):
        if read(f"{rp}/name") == "cdsp":
            state = read(f"{rp}/state")
            line("ok" if state == "running" else "fail", "CDSP (NPU processor)",
                 f"{os.path.basename(rp)} {state}, {read(f'{rp}/firmware')}")
            return
    line("fail", "CDSP (NPU processor)", "no remoteproc named cdsp")


def check_node(path, want_open):
    try:
        st = os.stat(path)
    except OSError:
        line("fail", path, "missing")
        return
    group = grp.getgrgid(st.st_gid).gr_name
    owner = pwd.getpwuid(st.st_uid).pw_name
    desc = f"{oct(st.st_mode & 0o777)[2:]} {owner}:{group}"
    if not want_open:
        line("ok", path, f"{desc} (root only, as meant)")
        return
    try:
        os.close(os.open(path, os.O_RDONLY | os.O_NONBLOCK))
        line("ok", path, f"{desc}, this user can open it")
    except OSError as e:
        line("fail", path, f"{desc}, this user cannot open it ({e.strerror}; join group {group})")


def check_dma_heap():
    p = "/dev/dma_heap/system"
    if os.access(p, os.R_OK | os.W_OK):
        line("ok", p, "this user can allocate")
    else:
        line("fail", p, "this user cannot allocate (group video)")


def check_qnn():
    htp = f"{QNN}/libQnnHtp.so"
    if not os.path.exists(htp):
        line("off", "QNN runtime", "not installed (hardware.nx809j.npu.qnn.enable)")
        return False
    store = os.path.realpath(htp).split("/lib/qnn/")[0]
    version = read(f"{store}/share/doc/qnn-runtime/QNN_VERSION") or "?"
    line("ok", "QNN runtime", f"QNN {version}, {QNN}")
    skel = "libQnnHtpV81Skel.so"
    adsp = os.environ.get("ADSP_LIBRARY_PATH")
    if adsp is None:
        line("fail", "ADSP_LIBRARY_PATH", "unset in this environment")
    else:
        hit = [d for d in adsp.split(";") if d and os.path.exists(f"{d}/{skel}")]
        line("ok" if hit else "fail", "ADSP_LIBRARY_PATH",
             f"{skel} in {hit[0]}" if hit else f"no {skel} in {adsp}")
    compat = "/usr/lib/qnn/libQnnHtp.so"
    line("ok" if os.path.exists(compat) else "fail", "/usr/lib/qnn", "links to " + os.path.realpath("/usr/lib/qnn"))
    return True


def ping_npud():
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(3)
    try:
        s.connect("\0denial-npud")
        s.sendall(struct.pack("<4I", 1, 0, 0, 0))
        buf = b""
        while len(buf) < 48:
            chunk = s.recv(48 - len(buf))
            if not chunk:
                raise OSError("closed")
            buf += chunk
        status, version = struct.unpack("<iI", buf[:8])
        return status, version
    finally:
        s.close()


def check_npud():
    if not unit_enabled("npud.service"):
        line("off", "npud", "not enabled (hardware.nx809j.npu.npud.enable)")
        return
    state = unit_active("npud.service")
    if state != "active":
        line("fail", "npud", f"npud.service is {state}")
        return
    try:
        status, version = ping_npud()
        line("ok" if status == 0 else "fail", "npud", f"PING answered, protocol v{version}")
    except OSError as e:
        line("fail", "npud", f"no PING answer on @denial-npud ({e})")
    check_fg_weights()


FG_FILES = ["/var/lib/npud/fg_rife422_qnn.bin", "/usr/share/npud/fg_rife422_qnn.bin"]


def fg_weights_flag():
    """The --fg-weights path in npud.service's command line, or None."""
    r = subprocess.run(["systemctl", "show", "-p", "ExecStart", "--value", "npud.service"],
                       capture_output=True, text=True)
    words = r.stdout.split()
    for i, w in enumerate(words[:-1]):
        if w == "--fg-weights":
            return words[i + 1]
    return None


def fg_header(path):
    """Why npud would refuse the file (fg-graph.c's checks), or None."""
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as f:
            head = f.read(20)
    except OSError as e:
        return e.strerror
    if size <= 20 or size > 64 << 20:
        return f"{size} bytes"
    magic, ver, layers, acts = struct.unpack("<8sIII", head)
    if (magic, ver, layers, acts) != (b"DFG422Q1", 1, 48, 96):
        return f"not a DFG422Q1 v1 bundle ({magic!r} v{ver}, {layers} layers, {acts} ranges)"
    return None


def check_fg_weights():
    """npud's frame generation: the weights file INIT_FG would load, in
    npud's order (--fg-weights, then FG_FILES)."""
    what = "npud frame generation (RIFE)"
    flag = fg_weights_flag()
    for path in ([flag] if flag else []) + FG_FILES:
        if not os.path.lexists(path):
            continue
        err = fg_header(path)
        if err:
            line("fail", what, f"{path}: {err}")
            return
        source = "hardware.nx809j.npu.npud.frameGeneration" if path == flag else "placed by hand"
        line("ok", what, f"on, {path} ({source})")
        return
    line("off", what, "off: no weights (hardware.nx809j.npu.npud.frameGeneration.enable, docs/npu.md)")


check_cdsp()
check_node("/dev/fastrpc-cdsp", True)
check_node("/dev/fastrpc-cdsp-secure", False)
check_dma_heap()
state = unit_active("cdsprpcd.service")
line("ok" if state == "active" else "fail", "cdsprpcd", state)
if check_qnn():
    check_npud()
sys.exit(1 if failed else 0)
