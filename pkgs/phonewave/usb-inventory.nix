# The NX809J adapter observes the configfs layout in device/usb-gadget.sh.
# The projection comes from recompithecus/phonewave (nx809j-phonewave-inventory).
# The caller supplies Python and adds lib/pythonX.Y/site-packages to its path.
# Observations are not grants. Do not run the collector at build time.
{
  runCommand,
  python3,
  phonewaveInventory,
}:
let
  device = ../../device/usb-inventory;
  projection = "${phonewaveInventory}/services/usb/usb-controls/inventory_projection.py";
in
runCommand "nx809j-usb-inventory" { } ''
  site=$out/${python3.sitePackages}
  install -Dm444 ${projection} "$site/inventory_projection.py"
  install -Dm444 ${device}/nx_capture.py "$site/nx_capture.py"
  install -Dm444 ${device}/nx_inventory.py "$site/nx_inventory.py"
  ${python3}/bin/python3 -IBS ${device}/test_inventory.py "$site"
''
