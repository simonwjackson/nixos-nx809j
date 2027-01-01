"""Run the built boot writers only in the diskless dummy UDC guest.

The failures are the kernel's own. Nothing opens /dev/hidg* or sends input.
"""
import errno
import json
import os
from pathlib import Path
import stat
import subprocess
import time

parent = Path('/sys/kernel/config/usb_gadget')
g = parent / 'nx809j'
config = g / 'configs/c.1'
controller = 'dummy_udc.0'
profiles = Path(Path('/profiles').read_text().strip())
lifeline = ('rndis.usb0', 'acm.GS0')
inputs = ('hid.keyboard', 'hid.trackpad', 'hid.gamepad')
fell_back = 'USB input failed (keyboard trackpad gamepad); binding RNDIS and ACM without it'


def guard():
    if not __debug__ or os.getppid() != 1 or os.uname().release != '6.18.53':
        raise SystemExit('not the guest')
    assert Path(__file__).resolve() == Path('/check.py') and Path('/usb-test-initramfs').is_file()
    assert {'usb_dummy_test', 'nx_usb_input'} <= set(Path('/proc/cmdline').read_text().split())
    assert os.listdir('/sys/class/net') == ['lo'] and not Path('/dev/sda').exists()
    assert os.listdir('/sys/class/udc') == [controller]
    assert Path('/sys/class/udc', controller).resolve(strict=True).is_relative_to(
        '/sys/devices/platform/dummy_udc.0')
    assert os.listdir(parent) == []


def wait(condition, what):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        value = condition()
        if value:
            return value
        time.sleep(.05)
    raise AssertionError('timeout: ' + what)


def boot(script):
    done = subprocess.run([script], env={'PATH': '/none'}, capture_output=True, text=True, timeout=20)
    print('EXIT', script, done.returncode, repr(done.stdout), repr(done.stderr))
    assert done.returncode == 0
    return done


def host_devices():
    found = Path('/sys/bus/usb/devices').glob('[0-9]*-*')
    return [d for d in found if ':' not in d.name]


def host_device(interfaces):
    """The gadget as the PC side sees it, configured on its first connection."""
    def ready():
        for device in host_devices():
            if len(list(device.glob('*:1.*'))) == interfaces:
                return device
    device = wait(ready, f'a host device with {interfaces} interfaces')
    assert len(host_devices()) == 1
    assert (device / 'bConfigurationValue').read_text() == '1\n'
    return device


def gadget(functions):
    """Everything that makes the gadget what it is, from both sides."""
    assert (g / 'UDC').read_text() == controller + '\n'
    assert set(os.listdir(g / 'functions')) == set(functions)
    assert set(os.listdir(config)) == {'MaxPower', 'bmAttributes', 'strings', *functions}
    for name in functions:
        assert (config / name).samefile(g / 'functions' / name)
    assert (g / 'os_desc/c.1').samefile(config)
    device = host_device(4 + len(functions) - len(lifeline))
    fields = ('idVendor', 'idProduct', 'bcdDevice', 'bcdUSB', 'bDeviceClass')
    return dict(
        {f: (g / f).read_text() for f in fields},
        host_product=(device / 'idProduct').read_text(),
        speed=(device / 'speed').read_text(),
        descriptors=(device / 'descriptors').read_bytes().hex(),
        net=sorted(os.listdir('/sys/class/net')),
        hidg=sorted(p.name for p in Path('/dev').glob('hidg*')),
    )


def remove_gadget():
    if (g / 'UDC').read_text().strip():
        (g / 'UDC').write_text('\n')
    wait(lambda: not host_devices(), 'the host side to disconnect')
    (g / 'os_desc/c.1').unlink()
    for link in [p for p in config.iterdir() if p.is_symlink()]:
        link.unlink()
    (config / 'strings/0x409').rmdir()
    config.rmdir()
    for function in (g / 'functions').iterdir():
        function.rmdir()
    (g / 'strings/0x409').rmdir()
    g.rmdir()


def bits(words):
    # sysfs prints the most significant 64-bit word first.
    value = 0
    for word in words.split():
        value = value << 64 | int(word, 16)
    return {n for n in range(value.bit_length()) if value >> n & 1}


def host_inputs(device):
    found = {}
    for node in Path('/sys/class/input').glob('input*'):
        path = str(node.resolve())
        if str(device.resolve()) + '/' in path:
            interface = int(path.split(':1.')[1].split('/')[0])
            caps = {c: bits((node / 'capabilities' / c).read_text()) for c in ('key', 'abs', 'rel')}
            assert interface not in found and list(node.glob('event*'))
            found[interface] = caps
    return found if len(found) == 3 else None


def passed(case, **facts):
    print('CASE', json.dumps(dict(case=case, result='pass', **facts)))


def check_input_gadget(original):
    state = gadget(lifeline + inputs)
    assert state['idProduct'] == '0x0117\n' and state['host_product'] == '0117\n'
    for name in inputs:
        for source in (profiles / name.removeprefix('hid.')).iterdir():
            assert (g / 'functions' / name / source.name).read_bytes() == source.read_bytes()
    assert state['hidg'] == ['hidg0', 'hidg1', 'hidg2']
    for name in state['hidg']:
        node = os.stat('/dev/' + name)
        assert stat.S_ISCHR(node.st_mode) and stat.S_IMODE(node.st_mode) == 0o600
        assert (node.st_uid, node.st_gid) == (0, 0)
    # RNDIS and ACM come first with the same interfaces and endpoints. Skip
    # the device descriptor and the configuration's total length and count.
    old, new = (bytes.fromhex(s['descriptors'])[18 + 9:] for s in (original, state))
    assert new.startswith(old) and len(new) > len(old)
    device = host_device(7)
    found = wait(lambda: host_inputs(device), 'three host input devices')
    keyboard, trackpad, gamepad = (found[i] for i in (4, 5, 6))
    assert {28, 29, 30} <= keyboard['key'] and not keyboard['abs']
    assert trackpad['abs'] == {0, 1} and not trackpad['rel']
    assert {0x110, 0x145, 0x14a} <= trackpad['key']
    assert gamepad['abs'] == set(range(6)) and gamepad['key'] == set(range(0x130, 0x13c))
    for interface, name in zip((4, 5, 6), inputs):
        print('HOST-INPUT', interface, name, {k: len(v) for k, v in found[interface].items()})
    return state


def check_fallback(case, original, reason):
    done = boot('/input')
    assert done.stdout == f'gadget bound to {controller}\n'
    assert fell_back in done.stderr and reason in done.stderr
    assert 'could not be removed' not in done.stderr and 'not restored' not in done.stderr
    state = gadget(lifeline)
    assert state == original, (state, original)
    assert 'already bound' in boot('/input').stdout and gadget(lifeline) == original
    passed(case, product=state['host_product'].strip(), interfaces=4, reason=reason)
    remove_gadget()


def high_speed(original):
    assert original['host_product'] == '0104\n' and not original['hidg']
    passed('no input option', product='0104', interfaces=4)

    assert boot('/input').stdout == (
        f'gadget bound to {controller} with USB input: keyboard trackpad gamepad\n')
    bound = check_input_gadget(original)
    assert 'already bound' in boot('/input').stdout and gadget(lifeline + inputs) == bound
    passed('input binds', product='0117', interfaces=7)
    remove_gadget()

    # The kernel has four HID minors. Two are taken, so the third function
    # fails after two were made.
    other = parent / 'other'
    other.mkdir()
    for name in ('hid.a', 'hid.b'):
        (other / 'functions' / name).mkdir()
    check_fallback('a function cannot be created', original, 'hid.gamepad')
    for name in ('hid.a', 'hid.b'):
        (other / 'functions' / name).rmdir()
    other.rmdir()

    # The kernel accepts this number but prints it another way.
    length = profiles / 'trackpad/report_length'
    length.write_bytes(b'0x5\n')
    check_fallback('an attribute reads back changed', original, 'does not read back as written')


def check_bind_failure(case, original):
    # The write to UDC reports only EBUSY. The kernel log has the cause.
    def failures():
        log = subprocess.run(['/bin/dmesg'], capture_output=True, text=True, check=True).stdout
        return log.count('hidg_bind FAILED'), log.count(f'failed to start nx809j: -{errno.ENODEV}')
    before = failures()
    check_fallback(case, original, 'echo: write error: Device or resource busy')
    assert failures() == tuple(n + 1 for n in before)


def full_speed(original):
    # A full-speed controller has no interrupt endpoint above 64 bytes, and
    # f_hid asks with the last bound function's report length. So the keyboard
    # binds, the trackpad gets no endpoint, and the kernel unwinds RNDIS, ACM
    # and one HID function: what a controller with too few endpoints does.
    length = profiles / 'keyboard/report_length'
    good = length.read_bytes()
    length.write_bytes(b'65\n')
    check_bind_failure('the bind fails at the second input function', original)
    length.write_bytes(good)
    # f_hid still asks for 65 bytes: the shipped attributes fail at the first.
    check_bind_failure('the bind fails at the first input function', original)


guard()
assert boot('/lifeline').stdout == f'gadget bound to {controller}\n'
first = gadget(lifeline)
remove_gadget()
if first['speed'] == '480\n':
    high_speed(first)
    print('PASS USB input at boot, high speed')
else:
    assert first['speed'] == '12\n'
    full_speed(first)
    print('PASS USB input at boot, full speed')
