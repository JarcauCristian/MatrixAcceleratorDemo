"""Verify the boot image against the non-HBM SoC map and 256-bit loader."""

import os
from pathlib import Path
import re
import struct
import subprocess
import unittest


BASE = 0x400000000
LIMIT = BASE + 5 * 1024 * 1024
ELF = Path("runs/v80/firmware/add.elf")
PREFIX = Path(os.environ["V80_RISCV"]) / "bin/riscv64-unknown-elf-"


class FirmwareTests(unittest.TestCase):
    def test_rv64_entry_segments_and_binary(self):
        image = ELF.read_bytes()
        self.assertEqual(image[:6], b"\x7fELF\x02\x01")
        self.assertEqual(struct.unpack_from("<HH", image, 16), (2, 243))
        entry, offset = struct.unpack_from("<QQ", image, 24)
        self.assertEqual(entry, BASE)
        size, count = struct.unpack_from("<HH", image, 54)
        code = []
        for i in range(count):
            kind, flags, pos, virt, phys, length, mem, _ = struct.unpack_from(
                "<II6Q", image, offset + i * size)
            if kind != 1:
                continue
            self.assertEqual(virt, phys)
            self.assertGreaterEqual(phys, BASE)
            self.assertEqual(phys % 32, 0)
            self.assertLessEqual(phys + mem, LIMIT - 16384)
            self.assertLessEqual(length, mem)
            self.assertLessEqual(pos + length, len(image))
            if length:
                self.assertEqual((flags, phys, length % 32), (5, BASE, 0))
                code.append(image[pos:pos + length])
        self.assertEqual(code, [ELF.with_suffix(".bin").read_bytes()])

    def test_symbols_and_stack(self):
        lines = subprocess.check_output([f"{PREFIX}nm", ELF], text=True).splitlines()
        self.assertFalse(any(line.strip().startswith("U ") for line in lines))
        symbols = {name: int(addr, 16) for addr, _, name in map(str.split, lines)}
        self.assertEqual(symbols["_start"], BASE)
        self.assertEqual(symbols["_stack_top"], LIMIT)
        self.assertLessEqual(symbols["_bss_end"], LIMIT - 16384)
        for name in ("lhs", "rhs", "result"):
            self.assertEqual(symbols[name] % 32, 0)
            self.assertGreaterEqual(symbols[name], symbols["_bss_start"])
            self.assertLessEqual(symbols[name] + 256, symbols["_bss_end"])

    def test_matrix_instruction_sequence(self):
        dump = subprocess.check_output([f"{PREFIX}objdump", "-d", ELF], text=True)
        self.assertEqual(re.findall(r"\s(v2d[\w.]+)\s", dump),
                         ["v2ddef32"] * 3 + ["v2dloc.rect"] * 3 +
                         ["v2dld", "v2dld", "v2dadd.vv", "v2dst"])


if __name__ == "__main__":
    unittest.main()
