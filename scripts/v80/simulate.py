"""Build a standalone simulation from the same pinned inputs as soc_tb."""

import argparse
from pathlib import Path
import subprocess


BUILD = Path("runs/v80")


def sources():
    for line in (BUILD / "soc.f").read_text().splitlines():
        if (line.startswith(("+define+", "+incdir+"))
                or "/ips/matrix_accelerator-" in line or "/ips/polymem-" in line
                or line.endswith(("/true_dual_one_clock.sv", "/core_v_xif.sv",
                                  "/axi_pkg.sv", "/axi_intf.sv", "/axi_dw_converter.sv"))):
            yield line


def simulate(name):
    top = name + "_tb"
    out = BUILD / name
    out.mkdir(exist_ok=True)
    listing = out / "inputs.f"
    listing.write_text("\n".join(sources()) + "\n")
    # Keep upstream width, latch and combinational assignment diagnostics visible.
    subprocess.run(["verilator", "--binary", "--timing", "--assert", "-j", "4", "-Wno-fatal",
                    "--timescale", "1ns/1ps", "--top-module", top,
                    "--Mdir", out / "obj", "-f", listing, f"tests/v80/{top}.sv"], check=True)
    subprocess.run([out / "obj" / ("V" + top)], check=True, timeout=30)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("name", choices=["polymem"])
    simulate(parser.parse_args().name)
