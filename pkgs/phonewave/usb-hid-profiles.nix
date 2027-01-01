# The HID function attributes as files, <capability>/<configfs attribute>,
# for the boot script. They come from Phonewave's attributes.py, through the
# library that pins it.
{
  runCommand,
  python3,
  usbHid,
}:
runCommand "nx809j-usb-hid-profiles" { nativeBuildInputs = [ python3 ]; } ''
  PYTHONPATH=${usbHid}/${python3.sitePackages}/nx_hid python3 -B - "$out" <<'PY'
  from pathlib import Path
  import sys

  from _attributes import PROFILES, hid_attributes

  for capability in PROFILES:
      folder = Path(sys.argv[1], capability)
      folder.mkdir(parents=True)
      for name, data in hid_attributes(capability).items():
          (folder / name).write_bytes(data)
  PY
''
