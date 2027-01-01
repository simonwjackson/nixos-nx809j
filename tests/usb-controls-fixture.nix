# Only this VM imports the packaged unit or defines its service account.
{
  testers,
  python3,
  util-linux,
  writeText,
  fixture,
}:
let
  client = writeText "usb-fixture-request.py" ''
    import socket
    import sys

    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as peer:
        peer.settimeout(12)
        try:
            peer.connect('/run/usb-controls-fixture/control')
        except PermissionError:
            print('inaccessible')
        else:
            peer.sendall(sys.argv[1].encode('ascii'))
            print(peer.recv(128).decode('ascii'))
  '';
in
testers.runNixOSTest {
  name = "usb-controls-fixture-systemd";
  nodes.machine = {
    users.groups.usb-controls = { };
    users.users.usb-controls = {
      isSystemUser = true;
      group = "usb-controls";
    };
    systemd.packages = [ fixture ];
  };
  testScript = ''
    import shlex

    unit = "usb-controls-fixture.service"
    runtime = "/run/usb-controls-fixture"

    def request(message: str, expected: str, user: str = "usb-controls") -> None:
        cmd = f"${util-linux}/bin/runuser -u {user} -- ${python3}/bin/python3 -BS ${client}"
        actual = machine.succeed(f"{cmd} {shlex.quote(message)}").strip()
        assert actual == expected, (message, actual, expected)

    def start_clean() -> None:
        machine.succeed(f"systemctl start {unit}")
        machine.wait_until_succeeds(f"test -S {runtime}/control", timeout=15)
        request("status", "ok off")

    machine.wait_for_unit("multi-user.target")
    machine.succeed(f"systemctl show {unit} -p ActiveState --value | grep -Fx inactive")
    machine.succeed(f"systemctl show {unit} -p LoadState --value | grep -Fx loaded")
    machine.succeed(f"test ! -e {runtime}")
    start_clean()
    machine.succeed(f"test $(stat -c %U:%G:%a {runtime}) = usb-controls:usb-controls:700")
    machine.succeed(f"test $(stat -c %U:%G:%a {runtime}/control) = usb-controls:usb-controls:600")
    pid = machine.succeed(f"systemctl show {unit} -p MainPID --value").strip()
    machine.succeed(f"test $(stat -c %u /proc/{pid}) = $(id -u usb-controls)")
    machine.succeed(f"grep -Eq '^CapEff:[[:space:]]+0+$' /proc/{pid}/status")
    request("enable disk", "inaccessible", "nobody")
    request("enable disk", "denied", "root")
    request("enable disk /etc/passwd", "invalid")
    request("status", "ok off")
    active: list[str] = []
    for name in ("disk", "keyboard", "trackpad", "gamepad", "mtp"):
        active.append(name)
        request(f"enable {name}", "ok " + ",".join(active))
    request("disable trackpad", "ok disk,keyboard,gamepad,mtp")
    request("status", "ok disk,keyboard,gamepad,mtp")
    machine.succeed(f"systemctl stop {unit}", f"test ! -e {runtime}")
    machine.succeed(f"systemctl show {unit} -p Result --value | grep -Fx success")
    start_clean()
    request("enable mtp", "ok mtp")
    machine.succeed(f"systemctl kill --signal=KILL {unit}")
    machine.wait_until_succeeds(f"systemctl is-failed {unit} && test ! -e {runtime}", timeout=15)
    machine.succeed(f"systemctl show {unit} -p Result --value | grep -Fx signal")
    start_clean()
    machine.succeed(f"systemctl stop {unit}", f"test ! -e {runtime}")
  '';
}
