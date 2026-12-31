# The public sources, all flake inputs (../flake.nix). linux-perpetua
# follows the newest integration tag of its fork recompithecus/perpetuum
# (../.github/workflows/bump-perpetua.yml);
# the port and its kernel move by hand (../docs/tracking.md). The phone's own files (firmware, uefi_a, ABL, vbmeta, gpt.txt)
# are never here: they enter the store by hash (requireFile).
#
# Exception to "sources are flake inputs": Mu-Silicium itself
# (../bootchain/esp/mu-silicium-source.nix) needs four of its submodules,
# recursively, and not the rest, which a flake input cannot select.
#
# Data, not sources: npud's frame-generation weights
# (./npud-fg-weights/default.nix) fetch the RIFE checkpoint and a Sintel
# frame by hash, so only a system that turns frame generation on downloads
# them.
inputs:
let
  # A flake file input is stored as `source`; tools that read a file's name
  # (pip wheels) get it back under its real name.
  named =
    name: input:
    builtins.path {
      path = input;
      inherit name;
    };
in
{
  # denialwm/linux-perpetua perpetua/v7.3 with the fixes that wait upstream,
  # as recompithecus/perpetuum's integration tag: the default kernel
  # (docs/perpetua.md).
  perpetua = inputs.nx809j-perpetua;
  # Reixo0/nx809j-mainline: device files and scripts, Canoe's patches; the
  # legacy kernel's config fragment.
  port = inputs.nx809j-port;
  # Reixo0/linux branch nx809j: linux-next with the port's patches/. Legacy
  # path only (kernel.source = "nx809j-mainline").
  linux = inputs.nx809j-linux;
  # Canoe boot manager (CANOE-BDS 7.0.11), its ABL patcher and canoe-image.
  canoe = inputs.nx809j-canoe;
  # The Mu-Silicium device port: nx809jPkg, driver extraction, esp-dispatch.
  # The legacy boot and the ESP's Mu fallback entry.
  muNx809j = inputs.nx809j-mu-silicium;
  # The AudioReach topology m4 library.
  audioreach = inputs.nx809j-audioreach;
  # hexagonrpc at the commit the port packages.
  hexagonrpc = inputs.nx809j-hexagonrpc;
  # Phonewave main: steinerd (sensors), hapticd (vibration).
  phonewave = inputs.nx809j-phonewave;
  # The Reixo0 fork: braun and braun-loopback (cameras).
  phonewaveCamera = inputs.nx809j-phonewave-camera;
  phonewaveUsb = inputs.nx809j-phonewave-usb;
  # The integration fork recompithecus/phonewave: npud.
  phonewaveNpud = inputs.nx809j-phonewave-npud;
  # Only the device-neutral inventory projection.
  phonewaveInventory = inputs.nx809j-phonewave-inventory;
  # denial-gaming: export_rife422.py, which makes npud's RIFE weights.
  denialGaming = inputs.nx809j-denial-gaming;
  # Practical-RIFE: the RIFE checkpoint's licence (MIT) and README.
  practicalRife = inputs.nx809j-practical-rife;
  # ARGS for Phonewave's voicegen (./phonewave/audio.nix).
  audioreachArgs = inputs.nx809j-audioreach-args;
  # tqftpserv 1.3 (the port's fedora/rpm/tqftpserv.spec).
  tqftpserv = inputs.nx809j-tqftpserv;
  # The Iris VA-API driver at the commit the port packages.
  irisVaapi = inputs.nx809j-iris-vaapi;
  # Qualcomm's FastRPC userspace, tag v1.0.10.
  fastrpc = inputs.nx809j-fastrpc;
  # The fingerprint stack's TEE client libraries (./fingerprint).
  quicTeec = inputs.nx809j-quic-teec;
  qcbor = inputs.nx809j-qcbor;
  minkipc = inputs.nx809j-minkipc;
  # Mu's Python tooling and its OneCrypto dependency.
  edk2PytoolLibrary = named "edk2_pytool_library-0.23.18-py3-none-any.whl" inputs.edk2-pytool-library;
  edk2PytoolExtensions = named "edk2_pytool_extensions-0.31.4-py3-none-any.whl" inputs.edk2-pytool-extensions;
  oneCrypto = named "OneCrypto-Accelerated.zip" inputs.mu-onecrypto;
}
