"""Tests for nx809j-fan-mode: the trips it writes, and its bus contract.

Run with DBUS_SESSION_BUS_ADDRESS set to a private bus (pkgs/fan-mode.nix
runs dbus-run-session). A temporary folder stands in for /sys/class/thermal.
"""
import asyncio
import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

from dbus_fast import BusType, Message, MessageType
from dbus_fast.aio import MessageBus

HERE = Path(__file__).parent
spec = importlib.util.spec_from_file_location("fan_mode", HERE / "nx809j-fan-mode.py")
fan_mode = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fan_mode)
POLICY = json.loads(Path(sys.argv.pop(1) if len(sys.argv) > 1 else "heat-policy.json").read_text())


def thermal_tree(root, policy, zone_type=None, temps=None):
    """A sysfs-like thermal folder: an unrelated zone, then the case zone."""
    other = root / "thermal_zone0"
    other.mkdir()
    (other / "type").write_text("cpu-0-0-0-thermal\n")
    zone = root / "thermal_zone7"
    zone.mkdir()
    (zone / "type").write_text((zone_type or policy["zone"]) + "\n")
    for index, trip in enumerate(policy["trips"]):
        temp = trip["temperature"] if temps is None else temps[index]
        (zone / f"trip_point_{index}_type").write_text(trip["type"] + "\n")
        (zone / f"trip_point_{index}_temp").write_text(f"{temp}\n")
    return zone


def temps(zone):
    return {
        trip["name"]: int((zone / f"trip_point_{i}_temp").read_text())
        for i, trip in enumerate(POLICY["trips"])
    }


class ZoneTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.root = Path(self.dir.name)

    def tearDown(self):
        self.dir.cleanup()

    def test_silent_moves_only_the_case_policy(self):
        zone_dir = thermal_tree(self.root, POLICY)
        zone = fan_mode.Zone(POLICY, self.root)
        self.assertEqual(zone.mode(), "normal")
        zone.apply("silent")
        now = temps(zone_dir)
        for name in ("fan1", "fan2", "fan3", "fan4"):
            self.assertEqual(now[name], 94000)
        self.assertEqual(now["fan0"], 35000)
        self.assertEqual(now["cpu1"], 39000)
        self.assertEqual(now["gpu1"], 36000)
        self.assertEqual(now["gpu4"], 44000)
        self.assertEqual(now["skin-critical"], 95000)
        self.assertEqual(zone.mode(), "silent")
        zone.apply("normal")
        self.assertEqual(temps(zone_dir), {t["name"]: t["temperature"] for t in POLICY["trips"]})

    def test_repairs_an_older_service_s_invalid_trips(self):
        old = [fan_mode.TEMP_INVALID if t["name"] in POLICY["silent"]["disable"] else t["temperature"] for t in POLICY["trips"]]
        zone_dir = thermal_tree(self.root, POLICY, temps=old)
        zone = fan_mode.Zone(POLICY, self.root)
        self.assertIsNone(zone.mode())
        zone.apply("silent")
        self.assertNotIn(fan_mode.TEMP_INVALID, temps(zone_dir).values())

    def test_refuses_a_zone_it_does_not_know(self):
        thermal_tree(self.root, POLICY, temps=[t["temperature"] + 500 for t in POLICY["trips"]])
        with self.assertRaises(fan_mode.PolicyError):
            fan_mode.Zone(POLICY, self.root)

    def test_refuses_a_zone_with_other_trips(self):
        zone_dir = thermal_tree(self.root, POLICY)
        (zone_dir / "trip_point_99_type").write_text("active\n")
        with self.assertRaises(fan_mode.PolicyError):
            fan_mode.Zone(POLICY, self.root)

    def test_missing_zone(self):
        thermal_tree(self.root, POLICY, zone_type="xo-thermal")
        with self.assertRaisesRegex(fan_mode.PolicyError, "no thermal zone"):
            fan_mode.Zone(POLICY, self.root)


class BusTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.dir = tempfile.TemporaryDirectory()
        root = Path(self.dir.name)
        (root / "thermal").mkdir()
        (root / "state").mkdir()
        self.zone_dir = thermal_tree(root / "thermal", POLICY)
        self.allowed = True
        self.service_bus = await MessageBus(bus_type=BusType.SESSION).connect()

        async def authorize(sender):
            return self.allowed

        self.service = fan_mode.FanModeService(
            self.service_bus,
            fan_mode.Zone(POLICY, root / "thermal"),
            fan_mode.State(root / "state"),
            authorize,
        )
        self.service.start()
        await self.service_bus.request_name(fan_mode.NAME)
        self.client = await MessageBus(bus_type=BusType.SESSION).connect()
        self.state_file = root / "state" / "mode"

    async def asyncTearDown(self):
        self.client.disconnect()
        self.service_bus.disconnect()
        self.dir.cleanup()

    async def call(self, member, signature="", body=()):
        return await self.client.call(
            Message(
                destination=fan_mode.NAME,
                path=fan_mode.PATH,
                interface=fan_mode.INTERFACE,
                member=member,
                signature=signature,
                body=list(body),
            )
        )

    async def mode(self):
        reply = await self.client.call(
            Message(
                destination=fan_mode.NAME,
                path=fan_mode.PATH,
                interface="org.freedesktop.DBus.Properties",
                member="Get",
                signature="ss",
                body=[fan_mode.INTERFACE, "Mode"],
            )
        )
        return reply.body[0].value

    async def test_toggle_inverts_each_time_and_announces(self):
        changes = []
        introspection = await self.client.introspect(fan_mode.NAME, fan_mode.PATH)
        proxy = self.client.get_proxy_object(fan_mode.NAME, fan_mode.PATH, introspection)
        props = proxy.get_interface("org.freedesktop.DBus.Properties")
        props.on_properties_changed(lambda iface, changed, _: changes.append(changed["Mode"].value))

        self.assertEqual(await self.mode(), "normal")
        reply = await self.call("Toggle")
        self.assertEqual(reply.body, ["silent"])
        self.assertEqual(await self.mode(), "silent")
        self.assertEqual(temps(self.zone_dir)["fan1"], 94000)
        self.assertEqual(self.state_file.read_text(), "silent\n")
        reply = await self.call("Toggle")
        self.assertEqual(reply.body, ["normal"])
        self.assertEqual(temps(self.zone_dir)["fan1"], 35000)
        await asyncio.sleep(0.1)
        self.assertEqual(changes, ["silent", "normal"])

    async def test_set_mode(self):
        await self.call("SetMode", "s", ["silent"])
        self.assertEqual(await self.mode(), "silent")
        reply = await self.call("SetMode", "s", ["loud"])
        self.assertEqual(reply.message_type, MessageType.ERROR)
        self.assertEqual(await self.mode(), "silent")

    async def test_unauthorized_caller_changes_nothing(self):
        self.allowed = False
        reply = await self.call("Toggle")
        self.assertEqual(reply.message_type, MessageType.ERROR)
        self.assertEqual(reply.error_name, "org.freedesktop.DBus.Error.AccessDenied")
        self.assertEqual(await self.mode(), "normal")
        self.assertEqual(temps(self.zone_dir)["fan1"], 35000)


if __name__ == "__main__":
    unittest.main()
