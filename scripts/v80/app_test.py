"""Drive the synchronous application interface with the real RV64 images."""
import os
from pathlib import Path
import subprocess

from boot import BUILD, RAM_BASE, RAM_SIZE, simulator, reference_image


OUT = BUILD / "app"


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
    files.extend(str(p.resolve()) for p in sorted(Path("src/v80").glob("*.sv")))
    listing.write_text("\n".join(files) + "\n")
    subprocess.run([tool, "--binary", "--timing", "--assert", "--timescale", "1ns/1ps",
                    "-DV80_APP", "-j", "8", "-Wno-fatal", "--top-module", "app_tb",
                    "--Mdir", OUT / "obj", "-f", listing, "tests/v80/app_tb.sv"],
                   env=env, check=True)
    run = subprocess.run(["obj/Vapp_tb", *args], cwd=OUT, text=True, timeout=120,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(run.stdout, end="", flush=True)
    run.check_returncode()
    if "PASS: V80 application host interface" not in run.stdout.splitlines():
        raise RuntimeError("incomplete host test")


if __name__ == "__main__":
    main()
