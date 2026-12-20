{
  lib,
  rustPlatform,
  fetchpatch,
  phonewave,
}:
let
  src = "${phonewave}/services/sensors/steinerd";
  # Phonewave 6c3c29d (2026-12-20): a claim that starts the orientation
  # forgets the old edge and returns with a fresh reading, so Denial's wake
  # (denialwm/denial 578bbea6, #473) lights the panel the way the phone is
  # held. Drop this patch once the phonewave pin holds 6c3c29d; the assert
  # below stops the build when it does.
  freshClaim = fetchpatch {
    url = "https://github.com/denialwm/phonewave/commit/6c3c29dfb811caa7c48405deba0fc4ee010569cf.patch";
    relative = "services/sensors/steinerd";
    hash = "sha256-V1MCNl3ajnPg9UWnFytt6MnQ6nGNnTi7JmqQNwAYZGQ=";
  };
  pinHasFreshClaim = lib.hasInfix "fn a_restart_reports_the_first_reading_at_once" (
    builtins.readFile "${src}/src/orientation.rs"
  );
in
assert lib.assertMsg (!pinHasFreshClaim)
  "steinerd: the phonewave pin already holds 6c3c29d; drop freshClaim from pkgs/phonewave/steinerd.nix";
rustPlatform.buildRustPackage {
  pname = "steinerd";
  version = "0.1.0-unstable-2026-12-17";
  inherit src;
  cargoLock.lockFile = "${src}/Cargo.lock";
  patches = [ freshClaim ];

  postInstall = ''
    install -Dm644 packaging/steinerd.service $out/lib/systemd/system/steinerd.service
    install -Dm644 packaging/org.steinerd.service $out/share/dbus-1/system-services/org.steinerd.service
    install -Dm644 packaging/org.steinerd.conf $out/share/dbus-1/system.d/org.steinerd.conf
    substituteInPlace $out/lib/systemd/system/steinerd.service \
      $out/share/dbus-1/system-services/org.steinerd.service \
      --replace-fail /usr/bin/steinerd "$out/bin/steinerd"
  '';

  meta = {
    description = "Phonewave service for Qualcomm sensors over QRTR";
    homepage = "https://github.com/denialwm/phonewave";
    license = lib.licenses.mit;
    platforms = [ "aarch64-linux" ];
    mainProgram = "steinerd";
  };
}
