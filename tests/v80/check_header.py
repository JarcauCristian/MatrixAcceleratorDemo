"""Verify GNU assembly and optimizer-visible effects of the C matrix macros."""

import os
from pathlib import Path
import re
import subprocess
import unittest


PREFIX = Path(os.environ["V80_RISCV"]) / "bin/riscv64-unknown-elf-"


def compile_probe(body):
    source = '#include "ImtMatrixAccelerator.h"\nint probe(void) {' + body + '}\n'
    return subprocess.check_output(
        [f"{PREFIX}gcc", "-march=rv64im_zicsr", "-mabi=lp64", "-mcmodel=medany",
         "-O2", "-Iapps/common/include", "-S", "-o", "-", "-x", "c", "-"],
        text=True, input=source)


class HeaderTests(unittest.TestCase):
    def test_signed_and_unsigned_definitions(self):
        for width in (8, 16, 32):
            for sign in ("", "u"):
                with self.subTest(width=width, sign=sign):
                    code = compile_probe(f"MA_DEFINE_{sign}int{width}_t(0,8,8); return 0;")
                    self.assertIn(f"v2ddef{sign}{width} x0", code)

    def test_store_invalidates_entire_matrix(self):
        code = compile_probe("int out[64]; out[1]=123; MA_STORE_REGISTER(0,out[0]); return out[1];")
        self.assertRegex(code.split("v2dst")[1], r"\blw\s")

    def test_load_observes_adjacent_input(self):
        code = compile_probe("int in[64]={0}; in[1]=123; MA_LOAD_REGISTER(0,in[0]); return 0;")
        self.assertTrue(re.search(r"\b123\b", code.split("v2dld")[0]), code)


if __name__ == "__main__":
    unittest.main()
