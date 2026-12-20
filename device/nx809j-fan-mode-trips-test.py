"""Tests for nx809j-fan-mode's trip plan: policy + mode -> trip writes.

No bus and no sysfs. A small model of the kernel's step_wise governor on the
case zone checks the fan level the writes lead to.
"""
import copy
import importlib.util
import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).parent
spec = importlib.util.spec_from_file_location("fan_mode", HERE / "nx809j-fan-mode.py")
fan_mode = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fan_mode)
POLICY = json.loads(Path(sys.argv.pop(1) if len(sys.argv) > 1 else "heat-policy.json").read_text())


class CaseZone:
    """The case zone as Linux 7.3 runs it for the fan (thermal_core.c,
    gov_step_wise.c). Each trip has one cooling instance with one exact
    state. Each poll, step_wise updates the instances of the valid trips
    only: reached gives the trip's level, cleared (below temperature minus
    hysteresis) gives none. An invalid trip is skipped, so its instance keeps
    its last target. The fan runs at the highest target of all instances."""

    def __init__(self, policy):
        self.trips = [dict(t) for t in policy["trips"]]
        self.reached = [False] * len(self.trips)
        self.target = [0] * len(self.trips)

    def write(self, writes):
        for index, temp in writes.items():
            self.trips[index]["temperature"] = temp

    def poll(self, case):
        for i, trip in enumerate(self.trips):
            if trip["temperature"] == fan_mode.TEMP_INVALID or trip["type"] == "critical":
                continue
            if case >= trip["temperature"]:
                self.reached[i] = True
            elif case < trip["temperature"] - trip["hysteresis"]:
                self.reached[i] = False
            self.target[i] = trip.get("cooling", {}).get("fan", 0) if self.reached[i] else 0
        return max(self.target)


class TripPlanTest(unittest.TestCase):
    def test_no_trip_is_ever_written_invalid(self):
        critical = min(t["temperature"] for t in POLICY["trips"] if t["type"] == "critical")
        for mode in fan_mode.MODES:
            for index, temp in fan_mode.trip_writes(POLICY, mode).items():
                trip = POLICY["trips"][index]["name"]
                self.assertNotEqual(temp, fan_mode.TEMP_INVALID, f"{mode} {trip}")
                self.assertGreater(temp, fan_mode.TEMP_INVALID, f"{mode} {trip}")
                if POLICY["trips"][index]["type"] != "critical":
                    self.assertLess(temp, critical, f"{mode} {trip}")

    def test_disabled_trips_park_one_degree_below_critical(self):
        writes = fan_mode.trip_writes(POLICY, "silent")
        names = [t["name"] for t in POLICY["trips"]]
        for name in POLICY["silent"]["disable"]:
            self.assertEqual(writes[names.index(name)], 94000)
        reachable = [
            temp
            for index, temp in writes.items()
            if names[index] not in POLICY["silent"]["disable"] and POLICY["trips"][index]["type"] != "critical"
        ]
        self.assertGreater(94000, max(reachable))

    def test_normal_is_the_kernel_s_trips_exactly(self):
        self.assertEqual(
            fan_mode.trip_writes(POLICY, "normal"),
            {i: t["temperature"] for i, t in enumerate(POLICY["trips"])},
        )
        fans = [t["temperature"] for t in POLICY["trips"] if t["name"].startswith("fan")]
        self.assertEqual(fans, [35000, 35000, 39000, 42000, 45000])

    def test_a_policy_without_a_critical_trip_is_refused(self):
        policy = copy.deepcopy(POLICY)
        policy["trips"] = [t for t in policy["trips"] if t["type"] != "critical"]
        with self.assertRaises(fan_mode.PolicyError):
            fan_mode.trip_writes(policy, "silent")

    def test_silent_normal_silent_from_a_hot_case(self):
        zone = CaseZone(POLICY)
        for case, mode, level in [
            (44700, "normal", 16),
            (44700, "silent", 3),
            (44700, "normal", 16),
            (44700, "silent", 3),
            (46000, "normal", 21),
            (46000, "silent", 3),
            (30000, "silent", 0),
        ]:
            zone.write(fan_mode.trip_writes(POLICY, mode))
            for _ in range(3):
                got = zone.poll(case)
            self.assertEqual(got, level, f"{mode} at {case}")

    def test_the_model_shows_the_invalid_trip_fault(self):
        """The model reproduces asama's fault: invalid trips keep the fan fast."""
        zone = CaseZone(POLICY)
        zone.write(fan_mode.trip_writes(POLICY, "normal"))
        self.assertEqual(zone.poll(44700), 16)
        names = [t["name"] for t in POLICY["trips"]]
        zone.write({names.index(n): fan_mode.TEMP_INVALID for n in POLICY["silent"]["disable"]})
        self.assertEqual(zone.poll(44700), 16)


class NoOtherInvalidWriter(unittest.TestCase):
    def test_only_the_constant_names_the_invalid_temperature(self):
        """A guard: no other line of the service spells -274000."""
        source = (HERE / "nx809j-fan-mode.py").read_text().splitlines()
        lines = [line for line in source if "274000" in line]
        self.assertEqual(lines, ["TEMP_INVALID = -274000"])


if __name__ == "__main__":
    unittest.main()
