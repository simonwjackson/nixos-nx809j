"""Validate NX809J configfs metadata from nx_capture before projecting inventory."""
import json
from inventory_projection import project
from nx_capture import capture, require, digest, C, G, observation_order, PREFIX, FIXED, ORDER


def positive(number):
    return type(number) is int and 0 < number < 2**64


def validate(data, *, storage=None):
    order = observation_order(storage)
    require(type(data) is dict and set(data) == {'rows', 'hashes'})
    rows = data['rows']
    require(type(rows) is list and 8 <= len(rows) <= 8 + 2 * len(order))
    require(data['hashes'] == [digest(rows)] * 3)
    index = {r['path']: r for r in rows}
    require(len(index) == len(rows))
    device = index[G]['device']
    require(positive(device))
    inodes = set()
    checked = set()

    def entry(path, kind, **values):
        row = index[path]
        inode = row['inode']
        require(positive(inode) and inode not in inodes and positive(row['device']))
        require(row == dict(path=path, kind=kind, inode=inode, device=device, **values))
        inodes.add(inode)
        checked.add(path)
        return device, inode

    # Reconstruct every directory listing and literal link rather than evaluating input.
    entry('usb_gadget', 'dir', value=repr(('nx809j',)))
    entry(G, 'dir')
    names = {n for n in order if 'functions/' + n in index}
    links = {n for n in order if C + '/' + n in index}
    entry('functions', 'dir', value=repr(tuple(sorted(names))))
    entry('configs', 'dir', value=repr(('c.1',)))
    entry(C, 'dir', value=repr(tuple(sorted(links | set(FIXED)))))
    for name, kind in FIXED.items():
        entry(C + '/' + name, kind)
    instances = {n: entry('functions/' + n, 'dir') for n in names}
    associations = {}
    for n in links:
        require(n in instances)
        target = ('functions/' + n, instances[n])
        entry(C + '/' + n, 'link', value=repr(PREFIX + n), target=repr(target))
        associations[n] = instances[n]
    require(checked == index.keys())
    return instances, associations


def consume(data, *, storage=None):
    order = ORDER
    try:
        order = observation_order(storage)
        return project(order, *validate(data, storage=storage))
    except (ValueError, TypeError, KeyError, RecursionError, OverflowError):
        return project(order)


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs))
    return obj


def saved(raw, *, storage=None):
    """Observe writer functions and optionally one exact mass_storage.<name>.

    Invalid configuration returns unknown base rows. An unexpected function
    or link invalidates the entire observation, including the base rows.
    """
    order = ORDER
    try:
        order = observation_order(storage)
        require(type(raw) is bytes and len(raw) <= 8192)
        return consume(json.loads(raw.decode('ascii'), object_pairs_hook=unique), storage=storage)
    except (ValueError, RecursionError):
        return project(order)


def inventory(*, storage=None):
    order = ORDER
    try:
        order = observation_order(storage)
        return consume(capture(storage=storage), storage=storage)
    except (OSError, ValueError, KeyError):
        return project(order)
