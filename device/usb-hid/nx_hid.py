"""One unlinked HID instance for the sole NX809J gadget writer, never a CLI.

The owner must exclude *all* other writers, including service restarts, for the
whole context. Hold LOCK_EX on the gadget directory in this process. Advisory
locking cannot exclude a nonparticipant, or make mkdir/open or stat/rmdir
atomic. The owner must also establish the board, role and physical isolation.
Never use this operation to detach a controller. An empty expected_udc means
pre-bind only. A changed or ambiguous object is left for owner reconciliation.
"""
import os
from contextlib import ExitStack, contextmanager
from pathlib import Path
import signal
import stat

from ._attributes import hid_attributes
from ._capture import C, FIXED, G, ORDER, PREFIX, require

_CONFIG = Path('/sys/kernel/config')
_GADGET = _CONFIG / G
_SIGNALS = {signal.SIGHUP, signal.SIGINT, signal.SIGTERM, signal.SIGQUIT}


def _owner(fd):
    require(type(fd) is int and fd >= 0)
    require(os.path.samestat(os.fstat(fd), _GADGET.lstat()))
    rows = Path(f'/proc/self/fdinfo/{fd}').read_text().splitlines()
    locks = [r.split() for r in rows if r.startswith('lock:')]
    require(any(r[2:6] == ['FLOCK', 'ADVISORY', 'WRITE', str(os.getpid())]
                and r[7:] == ['0', 'EOF'] for r in locks))
    mount = [r.split()[1] for r in rows if r.startswith('mnt_id:')]
    mounts = [r.split() for r in Path('/proc/self/mountinfo').read_text().splitlines()]
    here = [r for r in mounts if r[4] == str(_CONFIG)]
    require(len(here) == 1 and mount == [here[0][0]] and here[0][3] == '/')
    require(here[0][here[0].index('-') + 1] == 'configfs')
    require(not any(r[4].startswith(str(_CONFIG) + '/') for r in mounts))


def _detached(expected):
    require(type(expected) is str)
    require((_GADGET / 'UDC').read_bytes() == (expected + '\n').encode('ascii'))
    if expected:
        udcs = Path('/sys/class/udc')
        require(os.listdir(udcs) == [expected])
        require((udcs / expected / 'state').read_bytes() == b'not attached\n')
        require((udcs / expected / 'current_speed').read_bytes() == b'UNKNOWN\n')


def _hold(stack, path, *, parent=None):
    fd = os.open(path, os.O_PATH | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent)
    stack.callback(os.close, fd)
    return fd


def _baseline(stack, fd, expected, name):
    require(_GADGET.resolve(strict=True) == _GADGET)
    _owner(fd)
    _detached(expected)
    functions = _GADGET / 'functions'
    config = _GADGET / C
    desc = _GADGET / 'os_desc'
    dirs = [_GADGET.parent, _GADGET, functions, config.parent, config, desc]
    dirs.extend(functions / n for n in ORDER)
    held = {p: _hold(stack, p) for p in dirs}
    if expected:
        controller = Path('/sys/class/udc') / expected
        udc_ref = _hold(stack, controller.resolve(strict=True))
    metadata = ('idVendor', 'idProduct', 'bcdDevice', 'os_desc/use',
                'functions/rndis.usb0/dev_addr', 'functions/rndis.usb0/host_addr')
    original = {key: (_GADGET / key).read_bytes() for key in metadata}
    require(original['os_desc/use'] == b'1\n')
    links = {config / n: (PREFIX + n, functions / n) for n in ORDER}
    links[desc / 'c.1'] = ('../../../' + G + '/' + C, config)
    for link in links:
        held[link] = os.open(link, os.O_PATH | os.O_NOFOLLOW)
        stack.callback(os.close, held[link])

    def verify(owned=None):
        _owner(fd)
        _detached(expected)
        if expected:
            require(os.path.samestat(controller.stat(), os.fstat(udc_ref)))
        for key, value in original.items():
            require((_GADGET / key).read_bytes() == value)
        for path, ref in held.items():
            require(os.path.samestat(path.lstat(), os.fstat(ref)))
        require(os.listdir(_GADGET.parent) == [_GADGET.name])
        require(os.listdir(config.parent) == ['c.1'])
        require(set(os.listdir(config)) == set(FIXED) | set(ORDER))
        require(set(os.listdir(desc)) == {'use', 'b_vendor_code', 'qw_sign', 'c.1'})
        for link, (literal, target) in links.items():
            require(os.readlink(link) == literal)
            require(os.path.samestat(link.stat(), os.fstat(held[target])))
        require(set(os.listdir(functions)) == set(ORDER) | ({name} if owned is not None else set()))
        if owned is not None:
            require(os.path.samestat((functions / name).lstat(), os.fstat(owned)))
        _detached(expected)

    verify()
    return held[functions], verify


def _attribute(folder, key, data, verify):
    # configfs creates its attributes. Never create, truncate or unlink files.
    verify(folder)
    # Keep the attribute pinned across close and readback. A fresh configfs
    # lookup after the last reference is dropped can have a different inode.
    with ExitStack() as stack:
        def open_attr(flags):
            fd = os.open(key, flags | os.O_NOFOLLOW, dir_fd=folder)
            stack.callback(os.close, fd)
            return fd

        original = os.fstat(open_attr(os.O_PATH))
        require(stat.S_ISREG(original.st_mode))
        fd = os.open(key, os.O_WRONLY | os.O_NOFOLLOW, dir_fd=folder)
        try:
            require(os.path.samestat(original, os.fstat(fd)))
            verify(folder)
            require(os.write(fd, data) == len(data))
        finally:
            os.close(fd)
        reader = open_attr(os.O_RDONLY)
        require(os.path.samestat(original, os.fstat(reader)))
        require(os.read(reader, len(data) + 1) == data)


@contextmanager
def staged_hid(capability, *, owner_fd, expected_udc):
    """Yield the verified instance name. Only this operation can discard it."""
    require(type(capability) is str and capability in ('keyboard', 'trackpad', 'gamepad'))
    fields = hid_attributes(capability)
    require(set(fields) == {'protocol', 'subclass', 'report_length', 'report_desc', 'no_out_endpoint'})
    name = 'hid.' + capability
    with ExitStack() as stack:
        parent, verify = _baseline(stack, owner_fd, expected_udc, name)
        owned = None
        try:
            old = signal.pthread_sigmask(signal.SIG_BLOCK, _SIGNALS)
            try:
                verify()
                os.mkdir(name, dir_fd=parent)  # Never adopt an existing object.
                owned = _hold(stack, name, parent=parent)
            finally:
                signal.pthread_sigmask(signal.SIG_SETMASK, old)
            for key, data in fields.items():
                _attribute(owned, key, data, verify)
            verify(owned)
            yield name
        finally:
            if owned is not None:
                old = signal.pthread_sigmask(signal.SIG_BLOCK, _SIGNALS)
                try:
                    verify(owned)
                    os.rmdir(name, dir_fd=parent)
                    verify()
                finally:
                    signal.pthread_sigmask(signal.SIG_SETMASK, old)
