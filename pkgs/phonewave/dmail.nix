# dmail, Phonewave's modem service (services/modem/dmail): the modem over
# QMI/QRTR, mobile data on rmnet, SMS, calls and the modem's GNSS
# (org.dmail.Location1 and an NMEA socket for GeoClue).
#
# Installs what Phonewave's Makefile installs, minus what NixOS writes
# itself (../../modules/dmail.nix): the GeoClue drop-in, the sysusers
# file and modem-setup (this phone's modem starts by itself and must not be
# restarted: a modem restart resets the SoC).
{
  lib,
  rustPlatform,
  mobile-broadband-provider-info,
  phonewave,
}:
rustPlatform.buildRustPackage {
  pname = "dmail";
  version = "0.1.0-unstable-2026-12-17";
  src = "${phonewave}/services/modem/dmail";
  cargoLock.lockFile = "${phonewave}/services/modem/dmail/Cargo.lock";

  # IPv6 beside IPv4 on QMI mobile data: Phonewave's QMI data path asks
  # for IPv4 only. recompithecus/phonewave local/dmail-qmi-ipv6.
  patches = [ ./patches/dmail-qmi-ipv6.patch ];

  # The APN fallback reads the provider database from its FHS path.
  postPatch = ''
    substituteInPlace src/apn.rs --replace-fail \
      /usr/share/mobile-broadband-provider-info/serviceproviders.xml \
      ${mobile-broadband-provider-info}/share/mobile-broadband-provider-info/serviceproviders.xml
  '';

  # The device file Phonewave puts in this phone's boot tail.
  passthru.deviceFile = "${phonewave}/devices/nx809j/boot/tail/dmail/device.toml";

  postInstall = ''
    install -Dm644 packaging/dmail.service $out/lib/systemd/system/dmail.service
    substituteInPlace $out/lib/systemd/system/dmail.service \
      --replace-fail /usr/bin/dmail "$out/bin/dmail"
    install -Dm644 packaging/org.dmail.conf $out/share/dbus-1/system.d/org.dmail.conf
    # Bus activation, which Phonewave leaves out (its unit starts at boot):
    # a client that asks before dmail is up starts it instead of failing.
    install -Dm644 /dev/stdin $out/share/dbus-1/system-services/org.dmail.service <<EOF
    [D-BUS Service]
    Name=org.dmail
    Exec=/run/current-system/sw/bin/false
    User=root
    SystemdService=dmail.service
    EOF
  '';

  meta = {
    description = "Phonewave's modem service: SIM, mobile data, SMS, calls and GNSS over QMI";
    homepage = "https://github.com/denialwm/phonewave/tree/main/services/modem/dmail";
    license = lib.licenses.mit;
    platforms = [ "aarch64-linux" ];
    mainProgram = "dmail";
  };
}
