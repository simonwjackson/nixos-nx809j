# Stage-2 policy from the port's device/rootfs, unchanged:
#   90-nx809j-watchdog.conf   reset on a hang, panic 10 s before (pstore)
#   70-nx809j-hang.conf       soft and hard lockups panic
#   nx809j-cpufreq-boost.conf the prime cores' boost steps
#   nx809j-iris-vaapi.conf    the decoder's decode-order controls
{ config, lib, ... }:
let
  cfg = config.hardware.nx809j;
  f = cfg.packages.portRootfs;
in
{
  config = lib.mkIf cfg.enable {
    environment.etc = {
      "systemd/system.conf.d/90-nx809j-watchdog.conf".source =
        f "usr/lib/systemd/system.conf.d/90-nx809j-watchdog.conf";
      "sysctl.d/70-nx809j-hang.conf".source = f "usr/lib/sysctl.d/70-nx809j-hang.conf";
      "tmpfiles.d/nx809j-cpufreq-boost.conf".source = f "usr/lib/tmpfiles.d/nx809j-cpufreq-boost.conf";
      "modprobe.d/nx809j-iris-vaapi.conf".source = f "usr/lib/modprobe.d/nx809j-iris-vaapi.conf";
    };
  };
}
