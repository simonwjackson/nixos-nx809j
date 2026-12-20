"""nx809j-fan-mode: the phone's fan mode, normal or silent, on the system bus.

The kernel's heat policy (pkgs/kernel/perpetua/heat-policy.json) lives in
the case zone's trips. Silent mode moves those trips through their writable
temperatures: fan1-fan4 off, so fan0's quiet level is the most the case asks
for, and every passive step earlier.

A trip is turned off by parking it 1 °C below the zone's critical trip, never
by writing THERMAL_TEMP_INVALID. The governor skips an invalid trip, so the
fan level that trip had asked for stays: Silent mode would not slow a fan
that was already fast. A parked trip is valid and not reached, so the
governor lets its level go as it would for any trip the case is below. Nothing else changes: the LLC zones'
fan backstop, the CPU zones' passive trips and every critical trip stay the kernel's.

The mode is the one state the quick-settings tile and the game slider share.
It persists in $STATE_DIRECTORY/mode. When the service stops, the trips go
back to the kernel's values; the next start applies the saved mode again.

    org.nx809j.FanMode  /org/nx809j/FanMode
      property Mode  s   "normal" or "silent" (PropertiesChanged)
      method SetMode(s mode)
      method Toggle() -> s mode
    SetMode and Toggle ask polkit for org.nx809j.fan-mode.set.
"""
import argparse
import asyncio
import json
import os
import signal
import sys
from pathlib import Path

from dbus_fast import BusType, Message, MessageType, Variant
from dbus_fast.aio import MessageBus
from dbus_fast.service import PropertyAccess, ServiceInterface, dbus_property, method

NAME = "org.nx809j.FanMode"
PATH = "/org/nx809j/FanMode"
INTERFACE = "org.nx809j.FanMode"
ACTION = "org.nx809j.fan-mode.set"
MODES = ("normal", "silent")
# The thermal core's "no trip". The service never writes it; it only accepts
# it on a disabled trip, where an older version of the service left it.
TEMP_INVALID = -274000
# A disabled trip waits this far below the zone's lowest critical trip.
PARK_BELOW_CRITICAL = 1000
THERMAL = Path("/sys/class/thermal")


def log(message):
    print(f"nx809j-fan-mode: {message}", file=sys.stderr, flush=True)


class PolicyError(Exception):
    pass


def parked_temperature(policy):
    """Where a disabled trip waits: 1 °C below the zone's lowest critical
    trip, so above every temperature the case reaches while the kernel runs."""
    critical = [t["temperature"] for t in policy["trips"] if t["type"] == "critical"]
    if not critical:
        raise PolicyError(f"{policy['zone']}: no critical trip to park disabled trips below")
    return min(critical) - PARK_BELOW_CRITICAL


def trip_temps(policy):
    """Each trip of the policy as (index, trip, {mode: temperature}).
    A pure function of the policy: what Zone writes for each mode."""
    trips = policy["trips"]
    silent = policy["silent"]
    unknown = set(silent["disable"]) - {t["name"] for t in trips}
    if unknown:
        raise PolicyError(f"silent disables unknown trips {sorted(unknown)}")
    parked = parked_temperature(policy)
    targets = []
    for index, trip in enumerate(trips):
        normal = trip["temperature"]
        if trip["name"] in silent["disable"]:
            if trip["type"] == "critical":
                raise PolicyError(f"silent cannot disable the critical trip {trip['name']}")
            quiet = parked
        elif trip["type"] == "passive":
            quiet = normal + silent["passiveOffset"]
        else:
            quiet = normal
        targets.append((index, trip, {"normal": normal, "silent": quiet}))
    for index, trip, temps in targets:
        if trip["type"] == "critical":
            continue
        for mode, temp in temps.items():
            if temp <= TEMP_INVALID or temp > parked:
                raise PolicyError(f"trip {index} ({trip['name']}): {mode} {temp} is outside ({TEMP_INVALID}, {parked}]")
    return targets


def trip_writes(policy, mode):
    """{trip index: temperature} for one mode."""
    return {index: temps[mode] for index, _, temps in trip_temps(policy)}


class Zone:
    """The case zone's trips, by index, with their normal and silent temperatures."""

    def __init__(self, policy, root=THERMAL):
        self.policy = policy
        self.path = find_zone(root, policy["zone"])
        self.targets = trip_temps(policy)
        disabled = set(policy["silent"]["disable"])
        # The values check() accepts: a mode's, or an older service's
        # THERMAL_TEMP_INVALID on a disabled trip, which apply() then repairs.
        self.known = [
            set(temps.values()) | ({TEMP_INVALID} if trip["name"] in disabled else set())
            for _, trip, temps in self.targets
        ]
        self.check()

    def _file(self, index, what):
        return self.path / f"trip_point_{index}_{what}"

    def check(self):
        """Fails unless the zone has the policy's trips, each at a value of
        one of the modes: then the trips are ours to move."""
        count = len(list(self.path.glob("trip_point_*_type")))
        if count != len(self.targets):
            raise PolicyError(f"{self.path}: {count} trips, the policy has {len(self.targets)}")
        for index, trip, temps in self.targets:
            kind = self._file(index, "type").read_text().strip()
            if kind != trip["type"]:
                raise PolicyError(f"trip {index} ({trip['name']}): type {kind}, expected {trip['type']}")
            now = int(self._file(index, "temp").read_text())
            if now not in self.known[index]:
                raise PolicyError(f"trip {index} ({trip['name']}): {now}, expected one of {sorted(self.known[index])}")

    def mode(self):
        """The mode the trips are in now, or None when they are mixed."""
        for mode in MODES:
            if all(int(self._file(i, "temp").read_text()) == temps[mode] for i, _, temps in self.targets):
                return mode
        return None

    def apply(self, mode):
        for index, trip, temps in self.targets:
            path = self._file(index, "temp")
            if int(path.read_text()) != temps[mode]:
                path.write_text(str(temps[mode]))
        if self.mode() != mode:
            raise PolicyError(f"the trips did not take mode {mode}")


def find_zone(root, zone_type):
    for zone in sorted(root.glob("thermal_zone*")):
        try:
            if (zone / "type").read_text().strip() == zone_type:
                return zone
        except OSError:
            continue
    raise PolicyError(f"no thermal zone {zone_type}")


async def wait_for_zone(policy, seconds):
    """The zone appears once the ADC and generic-adc-thermal modules load."""
    for _ in range(seconds):
        try:
            return Zone(policy)
        except PolicyError as error:
            if not str(error).startswith("no thermal zone"):
                raise
        await asyncio.sleep(1)
    return Zone(policy)


class State:
    def __init__(self, directory):
        self.file = Path(directory) / "mode"

    def load(self):
        try:
            mode = self.file.read_text().strip()
        except OSError:
            return "normal"
        return mode if mode in MODES else "normal"

    def save(self, mode):
        tmp = self.file.with_suffix(".new")
        tmp.write_text(mode + "\n")
        os.replace(tmp, self.file)


class FanMode(ServiceInterface):
    """Mode is read through this interface; SetMode and Toggle arrive through
    FanModeService.handle, which knows the caller for polkit."""

    def __init__(self, mode):
        super().__init__(INTERFACE)
        self._mode = mode

    @dbus_property(access=PropertyAccess.READ)
    def Mode(self) -> "s":
        return self._mode

    def changed(self, mode):
        self._mode = mode
        self.emit_properties_changed({"Mode": mode})

    # Declared for introspection; FanModeService.handle answers them.
    @method()
    def SetMode(self, mode: "s"):
        raise RuntimeError("handled before the interface")

    @method()
    def Toggle(self) -> "s":
        raise RuntimeError("handled before the interface")


class FanModeService:
    def __init__(self, bus, zone, state, authorize=None):
        """authorize(sender) -> bool, polkit unless given."""
        self.bus = bus
        self.authorize = authorize or self.polkit
        self.zone = zone
        self.state = state
        self.lock = asyncio.Lock()
        self.interface = FanMode(state.load())

    def start(self):
        self.set(self.interface.Mode, announce=False)
        self.bus.export(PATH, self.interface)
        self.bus.add_message_handler(self.handle)

    def set(self, mode, announce=True):
        self.zone.apply(mode)
        self.state.save(mode)
        log(f"mode {mode}")
        if announce:
            self.interface.changed(mode)

    def handle(self, msg):
        if (
            msg.message_type != MessageType.METHOD_CALL
            or msg.interface != INTERFACE
            or msg.member not in ("SetMode", "Toggle")
        ):
            return None
        asyncio.get_running_loop().create_task(self.answer(msg))
        return True

    async def answer(self, msg):
        try:
            if not await self.authorize(msg.sender):
                reply = Message.new_error(msg, "org.freedesktop.DBus.Error.AccessDenied", f"not authorized for {ACTION}")
            else:
                async with self.lock:
                    if msg.member == "Toggle":
                        mode = "normal" if self.interface.Mode == "silent" else "silent"
                    else:
                        mode = msg.body[0] if msg.signature == "s" and msg.body else None
                    if mode not in MODES:
                        reply = Message.new_error(msg, "org.freedesktop.DBus.Error.InvalidArgs", f"mode is one of {MODES}")
                    else:
                        if mode != self.interface.Mode:
                            self.set(mode)
                        reply = (
                            Message.new_method_return(msg, "s", [mode])
                            if msg.member == "Toggle"
                            else Message.new_method_return(msg)
                        )
        except Exception as error:  # a failed write must not take the bus down
            log(f"{msg.member} failed: {error}")
            reply = Message.new_error(msg, "org.freedesktop.DBus.Error.Failed", str(error))
        self.bus.send(reply)

    async def polkit(self, sender):
        reply = await self.bus.call(
            Message(
                destination="org.freedesktop.PolicyKit1",
                path="/org/freedesktop/PolicyKit1/Authority",
                interface="org.freedesktop.PolicyKit1.Authority",
                member="CheckAuthorization",
                signature="(sa{sv})sa{ss}us",
                body=[["system-bus-name", {"name": Variant("s", sender)}], ACTION, {}, 0, ""],
            )
        )
        if reply.message_type == MessageType.ERROR:
            log(f"polkit: {reply.error_name} {reply.body}")
            return False
        return bool(reply.body[0][0])


async def serve(args):
    policy = json.loads(Path(args.policy).read_text())
    zone = await wait_for_zone(policy, args.wait)
    bus = await MessageBus(bus_type=BusType.SYSTEM).connect()
    service = FanModeService(bus, zone, State(args.state))
    service.start()
    await bus.request_name(NAME)
    log(f"serving {NAME} on {zone.path}")
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGTERM, signal.SIGINT):
        loop.add_signal_handler(sig, stop.set)
    await stop.wait()
    zone.apply("normal")
    log("stopped; the trips are the kernel's again")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--policy", required=True, help="heat-policy.json")
    parser.add_argument("--state", default=os.environ.get("STATE_DIRECTORY", "/var/lib/nx809j-fan-mode"))
    parser.add_argument("--wait", type=int, default=120, help="seconds to wait for the zone")
    parser.add_argument("--restore", action="store_true", help="put the trips back to normal and exit")
    args = parser.parse_args()
    try:
        if args.restore:
            Zone(json.loads(Path(args.policy).read_text())).apply("normal")
            return 0
        asyncio.run(serve(args))
    except PolicyError as error:
        log(f"refusing to touch the trips: {error}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
