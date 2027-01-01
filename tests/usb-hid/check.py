"""Diskless guest only. Never bind, report, or change a configuration after setup."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import sys


def guard():
    if not __debug__ or os.getppid() != 1 or os.uname().release != '6.18.53':
        raise SystemExit('not the guest')
    assert sys.flags.isolated and sys.dont_write_bytecode and sys.flags.no_site
    assert Path(__file__).resolve() == Path('/check.py') and Path('/usb-test-initramfs').is_file()
    assert {'usb_dummy_test', 'hid_unlinked'} <= set(Path('/proc/cmdline').read_text().split())
    assert os.listdir('/sys/class/net') == ['lo'] and not Path('/dev/sda').exists()
    assert os.listdir('/sys/class/udc') == ['dummy_udc.0']
    assert Path('/sys/class/udc/dummy_udc.0').resolve(strict=True).is_relative_to(
        '/sys/devices/platform/dummy_udc.0')
    assert os.listdir('/sys/kernel/config/usb_gadget') == []


guard()
sys.path.insert(0, '/')
import nx_hid
from nx_hid import _attributes

assert Path(nx_hid.__file__) == Path('/nx_hid/__init__.py')
assert hashlib.sha256(Path(_attributes.__file__).read_bytes()).hexdigest() == (
    'd83e2b947c79b81389ae95abbc0de052c749bd35d870e748547877a28661a052')
g = Path('/sys/kernel/config/usb_gadget/nx809j')
f = g / 'functions'
c = g / 'configs/c.1'
d = g / 'os_desc'
base = ('rndis.usb0', 'acm.GS0')
g.mkdir()
c.mkdir()
(d / 'use').write_bytes(b'1\n')
for name in base:
    (f / name).mkdir()
    (c / name).symlink_to(f / name)
(d / 'c.1').symlink_to(c)
print('ENCODING UDC', repr((g / 'UDC').read_bytes()), 'OS', repr((d / 'use').read_bytes()))
links = [c / n for n in base] + [d / 'c.1']
refs = [os.open(p, os.O_PATH | os.O_NOFOLLOW) for p in links]
before = [os.readlink(p) for p in links]
print('LINKS', before)


def intact(extra=None):
    assert (g / 'UDC').read_bytes() == b'\n' and not list(Path('/dev').glob('hidg*'))
    assert os.listdir(g / 'configs') == ['c.1']
    assert set(os.listdir(c)) == {*base, 'strings', 'MaxPower', 'bmAttributes'}
    assert set(os.listdir(f)) == set(base) | ({extra} if extra else set())
    assert [os.readlink(p) for p in links] == before
    assert all(os.path.samestat(p.lstat(), os.fstat(fd)) for p, fd in zip(links, refs))


def passed(label):
    intact()
    print('CASE', json.dumps(dict(case=label, result='pass')))


owner = os.open(g, os.O_RDONLY | os.O_DIRECTORY)
lock = lambda mode: fcntl.flock(owner, mode | fcntl.LOCK_NB)


def stage(profile='keyboard', fd=owner, expected=''):
    return nx_hid.staged_hid(profile, owner_fd=fd, expected_udc=expected)


def refused(context):
    try:
        with context:
            raise AssertionError('unexpected grant')
    except ValueError:
        return
    raise AssertionError('missing refusal')


intact()
refused(stage())
passed('no lock')
lock(fcntl.LOCK_SH)
refused(stage())
passed('shared lock')
lock(fcntl.LOCK_EX)
other = os.open(f, os.O_RDONLY | os.O_DIRECTORY)
fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
refused(stage(fd=other))
os.close(other)
passed('wrong locked directory')
refused(stage(expected='dummy_udc.0'))
passed('wrong controller state')
refused(stage('other'))
passed('unknown profile')

for profile in ('keyboard', 'trackpad', 'gamepad'):
    with stage(profile) as name:
        assert name == 'hid.' + profile
        intact(name)
        for attr, value in _attributes.hid_attributes(profile).items():
            actual = (f / name / attr).read_bytes()
            print('READBACK', json.dumps(dict(profile=profile, field=attr,
                  expected=value.hex(), actual=actual.hex())))
            assert actual == value
    passed(profile)

try:
    with stage():
        raise InterruptedError('synthetic interruption')
except InterruptedError:
    passed('exception cleanup')

# The test's independent writer owns any surviving or replacement instance.
# The library must neither adopt it nor discard it on a failed exit.
p = f / 'hid.keyboard'
p.mkdir()
prior = p.stat()
refused(stage())
assert os.path.samestat(prior, p.stat())
p.rmdir()
passed('pre-existing object retained')
for failure in ('lock loss', 'identity loss'):
    survivor = None
    try:
        with stage():
            if failure == 'lock loss':
                lock(fcntl.LOCK_UN)
            else:
                p.rmdir()
                p.mkdir()
            survivor = p.stat()
    except ValueError:
        assert survivor is not None and os.path.samestat(survivor, p.stat())
    else:
        raise AssertionError('cleanup did not refuse ' + failure)
    lock(fcntl.LOCK_EX)
    intact(p.name)
    assert os.path.samestat(survivor, p.stat())
    p.rmdir()
    passed(failure)
os.close(owner)
print('PASS HID owner unbound')
