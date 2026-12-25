#!/usr/bin/env python3
"""battery-pin-test.py tells the faults apart. The first two rows were measured on one board, before and after its repair."""

from pathlib import Path
import importlib.util
import unittest

spec = importlib.util.spec_from_file_location(
    "battery_pin_test", Path(__file__).resolve().parents[1] / "battery-pin-test.py")
pin_test = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pin_test)

USB = (2553, 3046, 710)


class DiagnoseTest(unittest.TestCase):
    def test_each_fault_gets_its_own_name(self):
        for d9, usb, result in (((0, 2604, 0), USB, "R1 is open"),
                                ((2068, 2848, 562), (2565, 3048, 710), "nothing is wrong"),
                                ((0, 2180, 0), USB, "no battery voltage gets to R1"),
                                ((0, 0, 0), USB, "D9 is shorted to ground"),
                                ((240, 3120, 0), USB, "the S3's D9 joint is open"),
                                ((3120, 3120, 640), USB, "R2 is open"),
                                ((988, 2708, 202), USB, "a joint is going bad (75k where 50k is right)"),
                                ((2068, 2848, 562), (60, 3120, 0), "no result")):
            with self.subTest(d9=d9, usb=usb):
                self.assertEqual(pin_test.diagnose(d9, usb)[0], result)


if __name__ == "__main__":
    unittest.main()
