# USB input at boot (hardware.nx809j.usbGadget.hid). ../pkgs/usb-gadget.nix
# puts this part into usb-gadget.sh just before its bind, still under the
# gadget lock, and sets hid_capabilities, hid_profiles and hid_product.
#
# Either the gadget binds with every input function and the script ends here,
# or all of them go and usb-gadget.sh binds RNDIS and ACM as without this
# part. The second bind works on the same gadget: none of these functions
# binds deactivated (only UVC and OBEX do, and a failed bind would then keep
# the controller off the bus), and the next bind releases claimed endpoints.

# Also clears what an interrupted run left: functions from before this start.
hid_detach() {
  local name failed=0
  for name in hid.keyboard hid.trackpad hid.gamepad; do
    if [ -L "configs/c.1/$name" ]; then rm "configs/c.1/$name" || failed=1; fi
    if [ -d "functions/$name" ]; then rmdir "functions/$name" || failed=1; fi
  done
  return "$failed"
}

# Callers test the result, which turns errexit off in here: check each step.
hid_attach() {
  local capability source attribute
  hid_detach || return 1
  for capability in "${hid_capabilities[@]}"; do
    mkdir "functions/hid.$capability" || return 1
    for source in "$hid_profiles/$capability"/*; do
      attribute=functions/hid.$capability/${source##*/}
      cat "$source" > "$attribute" || return 1
      # Not cmp: configfs reports a page as the size of every attribute.
      [ "$(od -An -v -tx1 "$attribute")" = "$(od -An -v -tx1 "$source")" ] || {
        echo "$attribute does not read back as written" >&2
        return 1
      }
    done
  done
  # After RNDIS and ACM, so that those keep their interfaces and endpoints.
  for capability in "${hid_capabilities[@]}"; do
    ln -s "functions/hid.$capability" configs/c.1/ || return 1
  done
  echo "$hid_product" > idProduct
}

lifeline_product=$(cat idProduct)
if hid_attach && echo "$UDC" > UDC; then
  echo "gadget bound to $UDC with USB input: ${hid_capabilities[*]}"
  exit 0
fi
echo "USB input failed (${hid_capabilities[*]}); binding RNDIS and ACM without it" >&2
hid_detach || echo "a USB input function could not be removed" >&2
echo "$lifeline_product" > idProduct || echo "idProduct not restored" >&2

