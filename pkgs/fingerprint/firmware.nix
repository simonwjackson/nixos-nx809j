# The Goodix fingerprint trusted app, goodixfp64.elf: the stock split image
# (goodixfp64.mdt + .b00-.b08 from the modem partition's image/, which
# Android mounts as vendor_firmware_mnt) assembled into one file by
# Phonewave's services/fingerprint/goodix/build.py --assemble-only, which
# keeps every signed segment and checks overlaps.
#
# The input is nx809j-goodixfp64.tar.gz, made from the phone's EDL dump
# (docs/fingerprint.md) and added to the store by hash. It is proprietary:
# this derivation and its output never go to a binary cache.
{
  runCommand,
  requireFile,
  python3,
  phonewave,
  # sha256 of nx809j-goodixfp64.tar.gz (hardware.nx809j.fingerprint.firmwareHash).
  hash,
}:
let
  tarball = requireFile {
    name = "nx809j-goodixfp64.tar.gz";
    sha256 = hash;
    message = ''
      nx809j-goodixfp64.tar.gz holds the NX809J's Goodix trusted app, from
      the modem partition of its EDL dump. It is proprietary and never
      downloaded. Make it and add it to the store (docs/fingerprint.md in
      github:simonwjackson/nixos-nx809j):

        tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
          -C <firmware dir>/modem/image -cf - goodixfp64.mdt goodixfp64.b0? \
          | gzip -n > nx809j-goodixfp64.tar.gz
        nix-store --add-fixed sha256 nx809j-goodixfp64.tar.gz
    '';
  };
in
runCommand "nx809j-goodixfp64"
  {
    nativeBuildInputs = [ python3 ];
    preferLocalBuild = true;
    allowSubstitutes = false;
  }
  ''
    mkdir -p in $out
    tar -xzf ${tarball} -C in
    # build.py refuses outputs inside its vault; point the vault elsewhere.
    PHONEWAVE_VAULT=$TMPDIR/vault python3 ${phonewave}/services/fingerprint/goodix/build.py \
      --assemble-only --firmware in --output $TMPDIR/out
    install -m 0644 $TMPDIR/out/goodixfp64.elf $out/goodixfp64.elf
    install -m 0644 $TMPDIR/out/firmware-manifest.json $out/firmware-manifest.json
  ''
