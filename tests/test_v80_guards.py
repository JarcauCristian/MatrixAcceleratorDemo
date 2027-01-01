"""Negative checks against the generated file list; run after v80_elaborate."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts/v80"))
import sources


class V80Guards(unittest.TestCase):
    def test_disabled_coprocessor_is_rejected(self):
        config = ROOT / "src/packages/ma_cv64a6_imac_config_pkg.sv"
        listing = (ROOT / "runs/v80/soc.f").read_text()
        self.assertIn(str(config), listing)
        with tempfile.TemporaryDirectory() as tmp:
            build = Path(tmp) / "runs/v80"
            build.mkdir(parents=True)
            changed = build / config.name
            changed.write_text(config.read_text().replace(
                "CVA6ConfigCvxifEn = 1", "CVA6ConfigCvxifEn = 0"))
            self.assertNotEqual(config.read_text(), changed.read_text())
            (build / "soc.f").write_text(listing.replace(str(config), str(changed)))
            run = subprocess.run([sys.executable, ROOT / "scripts/v80/elaborate.py"],
                                 cwd=tmp, capture_output=True, text=True)
            self.assertNotEqual(run.returncode, 0)
            self.assertIn("CVA6Cfg.CvxifEn = 1", run.stderr)

    def test_legacy_ip_link_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            link = Path(tmp) / "legacy"
            link.symlink_to(ROOT / "src/ips")
            for path in (link, link / ".keepme"):
                with self.assertRaisesRegex(SystemExit, "Unexpected Bender input"):
                    sources.checked_path(path, [ROOT / "src"])


if __name__ == "__main__":
    unittest.main()
