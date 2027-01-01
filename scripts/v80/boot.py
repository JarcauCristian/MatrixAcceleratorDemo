"""Boot the validated V80 addition image in the full RTL model."""

import hashlib
import os
from pathlib import Path
import re
import subprocess


BUILD = Path("runs/v80")
OUT = BUILD / "boot"
ELF = BUILD / "firmware/add.elf"
RAM_BASE = 0x400000000
RAM_SIZE = 5 * 1024 * 1024
REFERENCE_SHA256 = "c8a15d4d3c81c50dc44df76e3ff3691929b2f7d903ef305206d9adba3090fc82"


def reference_image(blob):
    if hashlib.sha256(blob).hexdigest() != REFERENCE_SHA256:
        raise ValueError("unexpected reference firmware; review the Phase 1 image and boot checks")
    return blob


def hex_image(blob):
    if not blob or len(blob) % 32 or len(blob) > RAM_SIZE:
        raise ValueError("expected complete 256-bit rows within on-chip RAM")
    return "".join(blob[i:i+32][::-1].hex() + "\n" for i in range(0, len(blob), 32))


def check_run(output):
    if not re.search(r"^PASS: CVA6 status=00 stop=ff XIF=10 CPU=64 RAM=64 cycles=[1-9]\d*$",
                     output, re.MULTILINE):
        raise RuntimeError("simulation exited without checking the complete result")


def simulator():
    env = os.environ.copy()
    tool = "verilator"
    if root := env.get("V80_SOC_VERILATOR_ROOT"):
        env["VERILATOR_ROOT"] = str(Path(root).resolve())
        tool = Path(env["VERILATOR_ROOT"]) / "bin/verilator"
    version = subprocess.check_output([tool, "--version"], env=env, text=True).strip()
    if not version.startswith("Verilator 5.054 "):
        raise SystemExit(f"Set V80_SOC_VERILATOR_ROOT to a Verilator 5.054 build; got {version}")
    print(version, flush=True)
    return tool, env


def build():
    tool, env = simulator()
    # Replace the DPI top; omit unused MOS pad primitives and DMI test drivers.
    skip = ("/src/tests/sim/soc_tb.sv", "/src/deprecated/pad_functional.sv", "/src/dmi_test.sv")
    listing = OUT / "inputs.f"
    lines = (BUILD / "soc.f").read_text().splitlines()
    listing.write_text("\n".join(line for line in lines if not line.endswith(skip)) + "\n")
    subprocess.run([tool, "--binary", "--timing", "--assert", "--timescale", "1ns/1ps",
                    "-j", "8", "-Wno-fatal", "--top-module", "boot_tb", "--Mdir", OUT / "obj",
                    "-f", listing, "tests/v80/boot_tb.sv"], env=env, check=True)


def simulate(blob, image):
    image.write_text(hex_image(blob))
    nm = Path(os.environ["V80_RISCV"]) / "bin/riscv64-unknown-elf-nm"
    symbols = subprocess.check_output([nm, ELF], text=True).splitlines()
    addr, = [int(a, 16) for a, _, name in map(str.split, symbols) if name == "result"]
    offset = addr - RAM_BASE
    if offset % 32 or not len(blob) <= offset <= RAM_SIZE - 256:
        raise ValueError(f"invalid result address {addr:#x}")
    print(f"Boot {len(blob)} bytes at {RAM_BASE:#x}, result at {addr:#x}", flush=True)
    # CVA6 writes trace_hart_0.dasm in its working directory. Keep the good
    # trace beside add.hex and let each fault run write into temporary storage.
    return subprocess.run([(OUT / "obj/Vboot_tb").resolve(), f"+image={image.name}",
                           f"+rows={len(blob)//32}", f"+result_row={offset//32}"],
                          cwd=image.parent, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, timeout=60)


def main():
    blob = reference_image(ELF.with_suffix(".bin").read_bytes())
    OUT.mkdir(exist_ok=True)
    build()
    run = simulate(blob, OUT / "add.hex")
    print(run.stdout, end="", flush=True)
    run.check_returncode()
    check_run(run.stdout)


if __name__ == "__main__":
    main()
