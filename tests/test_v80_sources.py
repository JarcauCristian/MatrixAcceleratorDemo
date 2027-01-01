"""Check the actual simulation file list produced by the V80 dependency setup."""

import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "runs/v80"


class V80Sources(unittest.TestCase):
    def test_soc_simulation_sources(self):
        run = subprocess.run(["make", "v80_sources"], cwd=ROOT, text=True,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(run.returncode, 0, run.stdout)
        entries = (BUILD / "soc.f").read_text().splitlines()
        files = [Path(s) for s in entries if s and not s.startswith(("+", "//"))]
        self.assertEqual([str(p) for p in files if not p.is_file()], [])
        self.assertEqual(len(files), len(set(files)))
        for line in entries:
            if line.startswith("+incdir+"):
                self.assertTrue(Path(line.removeprefix("+incdir+")).is_dir(), line)
        names = [p.name for p in files]
        for name in ("soc_tb.sv", "matrix_accelerator_soc.sv", "cva6.sv",
                     "matrix_accelerator.sv", "ma_newton_unit.sv", "core_v_xif.sv",
                     "m_row_col.sv", "prf2d_wrapper.sv", "ram_wrapper.sv",
                     "ma_cv64a6_imac_config_pkg.sv", "axi_xbar.sv", "sram.sv",
                     "true_dual_one_clock.sv", "systolic_array.sv"):
            self.assertEqual(names.count(name), 1, name)
        self.assertNotIn("axi_test.sv", names)
        self.assertIn("common/local/util/sram.sv", str(files[names.index("sram.sv")]))
        memory = files[names.index("true_dual_one_clock.sv")]
        original, = (BUILD / "ips").glob(
            "polymem-e8f0646d*/2dprf_sv/src/rtl/memory_templates/true_dual_one_clock.sv"
        )
        self.assertEqual(original.read_text().count("always_ff @(posedge clk)"), 2)
        self.assertEqual(memory.read_text(), original.read_text().replace(
            "always_ff @(posedge clk)", "always @(posedge clk)"))
        self.assertNotIn("m_row_col.sv.bak", names)
        self.assertNotIn("jtag_debugger.sv", names)
        self.assertFalse(any("/tests/vivado/" in str(p) for p in files))
        self.assertTrue(any("PRF_DOUBLE_FREQ" in s for s in entries))


if __name__ == "__main__":
    unittest.main()
