"""Drive the synchronous application interface with the real RV64 images."""
import os
from pathlib import Path
import subprocess
import sys

from boot import BUILD, RAM_BASE, RAM_SIZE, simulator, reference_image


XPM = "--xpm" in sys.argv
OUT = BUILD / ("app-xpm" if XPM else "app")


def prepare(name):
    elf = BUILD / f"firmware/{name}.elf"
    blob = elf.with_suffix(".bin").read_bytes()
    if name == "add":
        reference_image(blob)
    if not blob or len(blob) % 32 or len(blob) > 16384:
        raise ValueError(f"{name}: invalid image size")
    nm = Path(os.environ["V80_RISCV"]) / "bin/riscv64-unknown-elf-nm"
    symbols = subprocess.check_output([nm, elf], text=True).splitlines()
    addr, = [int(a, 16) for a, _, key in map(str.split, symbols) if key == "result"]
    offset = addr - RAM_BASE
    if offset % 32 or not len(blob) <= offset <= RAM_SIZE - 256:
        raise ValueError("invalid result location")
    words = [blob[i:i+4][::-1].hex() for i in range(0, len(blob), 4)]
    (OUT / f"{name}.hex").write_text("\n".join(words) + "\n")
    return [f"+{name}_words={len(words)}", f"+{name}_offset={offset}"]


def main():
    OUT.mkdir(exist_ok=True)
    args = prepare("add") + prepare("mul")
    tool, env = simulator()
    listing = OUT / "inputs.f"
    lines = (BUILD / "soc.f").read_text().splitlines()
    files = [s for s in lines if "/src/tests/" not in s and
             not s.endswith(("/pad_functional.sv", "/dmi_test.sv"))]
    # Exercise the actual FPGA cache RAM; CVA6's default model is simulation-only.
    wrapper, = [s for s in files if s.endswith("/tc_sram_wrapper.sv")]
    util = Path(wrapper).parent
    idx = files.index(wrapper)
    files[idx:idx+1] = [
        str(util.parents[2] / "vendor/pulp-platform/fpga-support/rtl/SyncSpRamBeNx64.sv"),
        str(util / "tc_sram_fpga_wrapper.sv"),
    ]
    files.extend(str(p.resolve()) for p in sorted(Path("src/v80").glob("*.sv")))
    vendor = []
    if XPM:
        # The pinned open-pin sink drives its own input in Vivado mode.
        # Use the empty simulation body solely for this output-less module.
        sink, = [s for s in files if s.endswith("/unread.sv")]
        adapter = OUT / "sink.sv"
        adapter.write_text(f'`undef TARGET_VIVADO\n`include "{sink}"\n`define TARGET_VIVADO\n')
        files[files.index(sink)] = str(adapter.resolve())
        data = Path(env["XILINX_VIVADO"]) / "data"
        vendor = ["-DTARGET_VIVADO", "-DUSE_ULTRA_RAM", data / "verilog/src/glbl.v"]
        vendor.extend(data / f"ip/xpm/{name}/hdl/{name}.sv"
                      for name in ("xpm_cdc", "xpm_memory", "xpm_fifo"))
    listing.write_text("\n".join(files) + "\n")
    subprocess.run([tool, "--binary", "--timing", "--assert", "--timescale", "1ns/1ps",
                    "-DV80_APP", "-j", "8", "-Wno-fatal", "--top-module", "app_tb",
                    "--Mdir", OUT / "obj", *vendor, "-f", listing, "tests/v80/app_tb.sv"],
                   env=env, check=True)
    run = subprocess.run(["obj/Vapp_tb", *args], cwd=OUT, text=True, timeout=120,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(run.stdout, end="", flush=True)
    run.check_returncode()
    if "PASS: V80 application host interface" not in run.stdout.splitlines():
        raise RuntimeError("incomplete host test")


if __name__ == "__main__":
    main()
