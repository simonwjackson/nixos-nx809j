# Package the disposable backend only. Nothing here binds a USB controller.
{
  lib,
  stdenvNoCC,
  python3,
  bash,
  coreutils,
  phonewaveUsb,
}:
stdenvNoCC.mkDerivation {
  pname = "usb-controls-fixture";
  version = "0-unstable-2026-12-31";
  src = "${phonewaveUsb}/services/usb/usb-controls";
  dontBuild = true;
  buildInputs = [
    python3
    bash
  ];
  installPhase = ''
    runHook preInstall
    base=$out/lib/usb-controls
    mkdir -p "$base/adapters"
    install -m755 fixture-service usb-controls fixture-backend validate-fixture "$base/"
    install -m644 attributes.py fixture.py local_service.py mtp_config.py lifecycle.sh "$base/"
    install -m755 adapters/{disk,hid,transfer} "$base/adapters/"
    unit=$out/lib/systemd/system/usb-controls-fixture.service
    install -Dm644 packaging/usb-controls-fixture.service "$unit"
    substituteInPlace "$unit" \
      --replace-fail /usr/lib/usb-controls/fixture-service "$base/fixture-service" \
      --replace-fail '[Service]' $'[Service]\nEnvironment=PATH=${lib.makeBinPath [ coreutils ]}'
    install -Dm644 LICENSE "$out/share/licenses/usb-controls-fixture/LICENSE"
    runHook postInstall
  '';
  meta = {
    description = "Unprivileged Phonewave USB controls fixture for synthetic files only";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
