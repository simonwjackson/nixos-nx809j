"""Exercise installed imports with invented metadata only, without configfs."""
import json
from pathlib import Path
import sys
from unittest.mock import patch

site = Path(sys.argv[1])
sys.path.insert(0, str(site))
import inventory_projection
import nx_capture
import nx_inventory as nx

for module in (inventory_projection, nx_capture, nx):
    assert Path(module.__file__).resolve() == site / (module.__name__ + '.py')


def sample(names, links):
    rows = []

    def entry(path, kind='dir', **fields):
        rows.append(dict(path=path, kind=kind, device=7, inode=len(rows)+1, **fields))
        return len(rows)

    entry('usb_gadget', value=repr(('nx809j',)))
    entry(nx.G)
    entry('functions', value=repr(tuple(sorted(names))))
    entry('configs', value=repr(('c.1',)))
    entry(nx.C, value=repr(tuple(sorted([*links, *nx.FIXED]))))
    for child, kind in nx.FIXED.items():
        entry(nx.C + '/' + child, kind)
    inodes = {name: entry('functions/' + name) for name in names}
    for name in links:
        entry(nx.C + '/' + name, 'link', value=repr(nx.PREFIX + name),
              target=repr(('functions/' + name, (7, inodes.get(name, 999)))))
    return rows


def envelope(rows):
    return dict(rows=rows, hashes=[nx.digest(rows)] * 3)


def encode(rows):
    return json.dumps(envelope(rows)).encode()


def statuses(rows, **options):
    return [r['association'] for r in nx.saved(encode(rows), **options)]


base = ('acm.GS0', 'rndis.usb0')
assert nx.ORDER == base
unknown = inventory_projection.project(base)
disk = 'mass_storage.disk_2-A'
full = (*base, disk)
unknown_full = inventory_projection.project(full)
plain = sample(base, base)
assert statuses(plain) == ['linked', 'linked']
assert statuses(plain, storage=disk) == ['linked', 'linked', 'not listed']
assert statuses(sample(base[:1], base[:1])) == ['linked', 'not listed']
for links, state in [(base, 'unlinked'), (full, 'linked')]:
    rows = sample(full, links)
    assert nx.saved(encode(rows)) == unknown
    assert statuses(rows, storage=disk) == ['linked', 'linked', state]
    assert statuses(rows, storage='mass_storage.other') == ['unknown'] * 3
    with patch.object(nx, 'capture', return_value=envelope(rows)) as capture:
        assert nx.inventory(storage=disk) == nx.saved(encode(rows), storage=disk)
        capture.assert_called_once_with(storage=disk)

for rows in (sample(base, full), sample(base, (*base, 'other')),
             sample((*full, 'other'), base), sample((*base, '../disk'), base)):
    assert nx.saved(encode(rows)) == unknown
    assert nx.saved(encode(rows), storage=disk) == unknown_full
for field, value in [('target', repr(('functions/' + disk, (7, 999)))),
                     ('value', repr('../outside')), ('value', repr('/tmp/disk'))]:
    rows = sample(full, full)
    rows[-1][field] = value
    assert nx.saved(encode(rows), storage=disk) == unknown_full

with patch.object(nx_capture.os, 'open', side_effect=AssertionError('unexpected filesystem access')):
    for bad in ('', 'mass_storage.', 'mass_storage..', 'mass_storage.a/b', 'mass_storage.a\\b',
                'mass_storage.abc\n', 'mass_storage.x\0', 'mass_storage.é', 'mass_storage.a.b',
                'mass_storage.' + 'a'*33, '../disk', '/tmp/disk', 'acm.other', 1, [], b'disk'):
        assert nx.saved(encode(plain), storage=bad) == unknown
        assert nx.inventory(storage=bad) == unknown
        try:
            nx_capture.capture(storage=bad)
        except ValueError:
            pass
        else:
            raise AssertionError(bad)
assert nx.saved(b'{') == unknown
with patch.object(nx, 'capture', side_effect=PermissionError):
    assert nx.inventory() == unknown
    assert nx.inventory(storage=disk) == unknown_full
print('Installed imports, base, optional disk, unknown entries, unsafe names and links passed')
