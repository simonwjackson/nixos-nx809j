# Stage-2 policy from the port's device/rootfs, unchanged:
#   90-nx809j-watchdog.conf   reset on a hang, panic 10 s before (pstore)
#   70-nx809j-hang.conf       soft and hard lockups panic
#   nx809j-cpufreq-boost.conf the prime cores' boost steps
#   nx809j-iris-vaapi.conf    the decoder's decode-order controls
#
# On linux-perpetua the systemd hardware watchdog stays off, as on
# Phonewave: running while user space is frozen for s2idle, it reset the
# phone (docs/fingerprint.md, "handoff"; 259 sleeps without it, 0 resets).
{ config, lib, ... }:
let
  cfg = config.hardware.nx809j;
  f = cfg.packages.portRootfs;
in
{
  config = lib.mkIf cfg.enable {
    environment.etc = {
      "systemd/system.conf.d/90-nx809j-watchdog.conf" = lib.mkIf (cfg.kernel.source != "perpetua") {
        source = f "usr/lib/systemd/system.conf.d/90-nx809j-watchdog.conf";
      };
      "sysctl.d/70-nx809j-hang.conf".source = f "usr/lib/sysctl.d/70-nx809j-hang.conf";
      "tmpfiles.d/nx809j-cpufreq-boost.conf".source = f "usr/lib/tmpfiles.d/nx809j-cpufreq-boost.conf";
      "modprobe.d/nx809j-iris-vaapi.conf".source = f "usr/lib/modprobe.d/nx809j-iris-vaapi.conf";
    };
  };
}
