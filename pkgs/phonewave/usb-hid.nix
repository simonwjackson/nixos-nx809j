# Library only, deliberately not an output, unit or part of system activation.
# At boot only its attributes count, as files (./usb-hid-profiles.nix).
# Supply sources.phonewaveUsb from the same locked input as usb-controls-fixture.
{
  runCommand,
  python3,
  phonewaveUsb,
}:
let
  attributes = "${phonewaveUsb}/services/usb/usb-controls/attributes.py";
in
assert
  builtins.hashFile "sha256" attributes
  == "d83e2b947c79b81389ae95abbc0de052c749bd35d870e748547877a28661a052";
runCommand "nx809j-usb-hid-library" { } ''
  site=$out/${python3.sitePackages}/nx_hid
  install -Dm444 ${../../device/usb-hid/nx_hid.py} "$site/__init__.py"
  install -Dm444 ${attributes} "$site/_attributes.py"
  install -Dm444 ${../../device/usb-inventory/nx_capture.py} "$site/_capture.py"
''
