"""Verify that six broken copies of the reference image fail for the right reason."""

from pathlib import Path
import struct
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/v80"))
from boot import ELF, OUT, reference_image, simulate


# Byte offset, original word, replacement, required diagnostic.
# Keep the checks specific to the validated GNU reference build.
CASES = (
    (0x00, 0x00500117, 0x0000006f, "boot timeout"),            # j .
    (0x18, 0x0ff0000f, 0x00100073, "firmware status=fe"),      # ebreak
    (0x50, 0x00a28123, 0x00000013, "stop before status"),      # nop the status store
    (0x120, 0x00000513, 0x00100513, "firmware status=01"),     # return 1
    (0xf4, 0xfbc00793, 0x02c0006f, "CPU loads=0"),            # jump past readback
    (0x54, 0x0ff0000f, 0xfe08ae23, "RAM[63]=0 expected 58"),  # sw zero,-4(a7)
)


def main():
    original = reference_image(ELF.with_suffix(".bin").read_bytes())
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        image = Path(tmp) / "fault.hex"
        for offset, old, new, diagnostic in CASES:
            data = bytearray(original)
            if struct.unpack_from("<I", data, offset)[0] != old:
                raise RuntimeError(f"review firmware test at offset {offset:#x}")
            struct.pack_into("<I", data, offset, new)
            run = simulate(data, image)
            if not run.returncode or diagnostic not in run.stdout or "PASS:" in run.stdout:
                raise RuntimeError(f"expected rejection: {diagnostic}\n{run.stdout[-1200:]}")
            print(f"Rejected image at {offset:#x}: {diagnostic}")
    print("PASS: six boot faults detected")


if __name__ == "__main__":
    main()
