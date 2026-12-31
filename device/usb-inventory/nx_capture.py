"""Linux metadata only. No device or attribute reads."""
import hashlib
import json
import os
import re
import stat
from contextlib import ExitStack

G = 'usb_gadget/nx809j'
C = 'configs/c.1'
# The two functions created by device/usb-gadget.sh.
ORDER = ('acm.GS0', 'rndis.usb0')
FIXED = {'MaxPower':'file', 'bmAttributes':'file', 'strings':'dir'}
PREFIX = '../../../../usb_gadget/nx809j/functions/'


def require(ok):
    if not ok:
        raise ValueError('unknown')


def observation_order(storage=None):
    """Allow at most one explicitly named storage function, never a path.

    No entry in a listing or saved envelope may expand the observed set.
    A name selects metadata only; it says nothing about grants or host access.
    """
    if storage is None:
        return ORDER
    require(type(storage) is str and re.fullmatch(r'mass_storage\.[A-Za-z0-9][A-Za-z0-9_-]{0,31}', storage))
    return (*ORDER, storage)


def digest(data):
    return hashlib.sha256(json.dumps(data,sort_keys=True).encode()).hexdigest()


def identity(st):
    return st.st_dev,st.st_ino


def capture(*, storage=None):
    allowed = set(observation_order(storage))
    with ExitStack() as stack:
        refs = {}
        kinds = {}
        def hold(key,kind):
            parent,_,leaf = key.rpartition('/')
            fd = os.open(leaf,os.O_PATH|os.O_NOFOLLOW,dir_fd=refs[parent])
            stack.callback(os.close,fd)
            st = os.fstat(fd)
            require({'dir':stat.S_ISDIR,'link':stat.S_ISLNK,'file':stat.S_ISREG}[kind](st.st_mode))
            if key.startswith('usb_gadget'):
                require(st.st_dev == os.fstat(refs['']).st_dev)
            refs[key]=fd
            kinds[key]=kind

        def listing(key):
            fd=os.open('.',os.O_DIRECTORY|os.O_RDONLY,dir_fd=refs[key])
            try:return tuple(sorted(os.listdir(fd)))
            finally:os.close(fd)

        refs['']=os.open('/sys/kernel/config',os.O_PATH|os.O_DIRECTORY|os.O_NOFOLLOW)
        stack.callback(os.close,refs[''])
        for key in ('usb_gadget',G,G+'/functions',G+'/configs',G+'/'+C):hold(key,'dir')
        lists={k:listing(k) for k in ('usb_gadget',G+'/functions',G+'/configs',G+'/'+C)}
        require(lists['usb_gadget']==('nx809j',) and lists[G+'/configs']==('c.1',))
        names=set(lists[G+'/functions']); config=set(lists[G+'/'+C])
        require(names <= allowed and set(FIXED) <= config and config <= names | set(FIXED))
        for name in sorted(names):hold(G+'/functions/'+name,'dir')
        for name in sorted(config):hold(G+'/'+C+'/'+name,FIXED.get(name,'link'))

        def snapshot():
            require(identity(os.stat('/sys/kernel/config',follow_symlinks=False))==identity(os.fstat(refs[''])))
            require(all(listing(k)==v for k,v in lists.items()))
            rows=[]
            for key,kind in kinds.items():
                parent,_,leaf=key.rpartition('/')
                st=os.stat(leaf,dir_fd=refs[parent],follow_symlinks=False)
                require(identity(st)==identity(os.fstat(refs[key])))
                row=dict(path=key[len(G)+1:] if key.startswith(G+'/') else key,
                         kind=kind,inode=st.st_ino,device=st.st_dev)
                if key in lists:row['value']=repr(lists[key])
                if kind=='link':
                    # Read the pinned link itself. Never resolve arbitrary text or emit it.
                    raw=os.readlink('',dir_fd=refs[key])
                    require(raw==PREFIX+leaf)
                    row['value']=repr(raw)
                    dest='functions/'+leaf
                    require(leaf in names)
                    # Linux configfs generated link, exact relative route above; verify
                    # endpoint against the independently held direct child directory.
                    target=os.stat(leaf,dir_fd=refs[parent])
                    require(identity(target)==identity(os.fstat(refs[G+'/'+dest])))
                    require(identity(os.stat(leaf,dir_fd=refs[parent],follow_symlinks=False))==identity(st))
                    row['target']=repr((dest,identity(target)))
                rows.append(row)
            return rows

        samples=[snapshot() for _ in range(3)]
        require(samples[0]==samples[1]==samples[2])
        return dict(hashes=[digest(s) for s in samples],rows=samples[0])
