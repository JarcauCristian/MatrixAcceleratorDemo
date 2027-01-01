import unittest

from scripts.v80.boot import hex_image, check_run, reference_image


class BootTests(unittest.TestCase):
    def test_altered_reference_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "reference firmware"):
            reference_image(bytes(320))

    def test_lowest_byte_becomes_low_lane_of_first_row(self):
        blob = b"\x17\x01\x50\x00" + bytes(27) + b"\x11" + b"\x22" + bytes(31)
        self.assertEqual(hex_image(blob), "11" + "00"*27 + "00500117\n" + "00"*31 + "22\n")

    def test_incomplete_or_oversized_image(self):
        for size in (0, 31, 33, 5*1024*1024+32):
            with self.subTest(size=size), self.assertRaises(ValueError):
                hex_image(bytes(size))

    def test_finish_is_not_a_pass(self):
        for output in ("", "Verilog $finish", "PASS: other", "PASS: CVA6 status=fe"):
            with self.subTest(output=output), self.assertRaises(RuntimeError):
                check_run(output)
        check_run("PASS: CVA6 status=00 stop=ff XIF=10 CPU=64 RAM=64 cycles=3400\n")
