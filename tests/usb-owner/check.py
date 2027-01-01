"""Run the unmodified boot writer only in the diskless dummy UDC guest."""
import fcntl
import os
from pathlib import Path
import subprocess
import time

parent = Path('/sys/kernel/config/usb_gadget')
g = parent / 'nx809j'
controller = 'dummy_udc.0'


def guard():
    if not __debug__ or os.getppid() != 1 or os.uname().release != '6.18.53':
        raise SystemExit('not the guest')
    assert Path(__file__).resolve() == Path('/check.py') and Path('/usb-test-initramfs').is_file()
    assert {'usb_dummy_test', 'nx_owner_lock'} <= set(Path('/proc/cmdline').read_text().split())
    assert os.listdir('/sys/class/net') == ['lo'] and not Path('/dev/sda').exists()
    assert os.listdir('/sys/class/udc') == [controller]
    assert Path('/sys/class/udc', controller).resolve(strict=True).is_relative_to(
        '/sys/devices/platform/dummy_udc.0')
    assert os.listdir(parent) == []


def start():
    return subprocess.Popen(['/owner-bin/bash', '-euo', 'pipefail', '/usb-gadget.sh'],
                            env={'PATH': '/owner-bin'}, stdout=subprocess.PIPE, text=True)


def finish(proc):
    output, _ = proc.communicate(timeout=15)
    print('EXIT', proc.pid, proc.returncode, repr(output))
    assert proc.returncode == 0
    return output


def hold(path):
    fd = os.open(path, os.O_DIRECTORY | os.O_RDONLY)
    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    return fd


def queued(fd, writers):
    # Observe blocked kernel lock requests, not a sleep or a process still alive.
    st = os.fstat(fd)
    key = f'{os.major(st.st_dev):02x}:{os.minor(st.st_dev):02x}:{st.st_ino}'
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        assert all(p.poll() is None for p in writers)
        rows = Path('/proc/locks').read_text().splitlines()
        blocked = [r for r in rows if r.split()[1:5] == ["->", "FLOCK", "ADVISORY", "WRITE"]
                   and key in r.split()]
        if len(blocked) == len(writers):
            print('BLOCKED', key, blocked)
            return
        time.sleep(.02)
    raise AssertionError(rows)


def recovery():
    assert (g / 'UDC').read_bytes() == b'dummy_udc.0\n'
    assert set(os.listdir(g / 'functions')) == {'acm.GS0', 'rndis.usb0'}
    c = g / 'configs/c.1'
    assert set(os.listdir(c)) == {'MaxPower', 'bmAttributes', 'strings', 'acm.GS0', 'rndis.usb0'}
    assert (g / 'os_desc/c.1').samefile(c)
    for name in ('rndis.usb0', 'acm.GS0'):
        assert (c / name).samefile(g / 'functions' / name)
    return [(p.lstat().st_ino, os.readlink(p)) for p in
            (c / 'rndis.usb0', c / 'acm.GS0', g / 'os_desc/c.1')]


guard()
gate = hold(parent)
# A held lock must fail visibly and create nothing.
late = subprocess.run(['/owner-bin/bash', '-euo', 'pipefail', '/usb-gadget.sh'],
                      env={'PATH': '/owner-bin'}, capture_output=True, text=True, timeout=45)
print('TIMEOUT', late.returncode, repr(late.stderr))
assert late.returncode == 1 and 'holds the parent lock' in late.stderr and not g.exists()
starts = [start(), start()]
queued(gate, starts)
assert not g.exists()
os.close(gate)
bound = 'gadget bound to dummy_udc.0\n'
already = 'gadget already bound to dummy_udc.0\n'
assert sorted(map(finish, starts)) == sorted([bound, already])
links = recovery()
owner = hold(g)
restart = start()
queued(owner, [restart])
assert recovery() == links
os.close(owner)
assert finish(restart) == already and recovery() == links
os.close(hold(g))
os.close(hold(parent))
print('PASS serialized NX owner')
