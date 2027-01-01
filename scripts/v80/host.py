"""V80 application protocol. Transport supplies ordered 32-bit read/write operations."""
import hashlib
import struct
from pathlib import Path

from boot import REFERENCE_SHA256

RAM = 0x10000
IMAGES = {
    "add": (REFERENCE_SHA256, 0x340),
    "mul": ("2d9bf5dd06e3dd9ccc8a2c24cf6b57bc61feafb7b2fb6f049f7781c87d144709", 0x3a0),
}


def load(name):
    digest, offset = IMAGES[name]
    blob = Path(f"runs/v80/firmware/{name}.bin").read_bytes()
    if hashlib.sha256(blob).hexdigest() != digest:
        raise ValueError(f"{name}: unexpected firmware; review layout and inputs")
    if name == "add":
        expected = list(range(-68, 60, 2))
    else:
        lhs = [(i*i + 17*i + 9) % 113 - 57 for i in range(64)]
        rhs = [(3*i*i + 7*i + 11) % 127 - 64 for i in range(64)]
        expected = [sum(x*y for x, y in zip(lhs[i:i+8], rhs[j::8]))
                    for i in range(0, 64, 8) for j in range(8)]
    return blob, offset, expected


def execute(bus, blob, offset, expected, polls=10000):
    """Run on an exclusively owned application. The transport must bound each I/O."""
    if len(expected) != 64 or not blob or len(blob) % 4 or offset % 32 or not (
            len(blob) <= offset <= 5*1024*1024 - 256):
        raise ValueError("invalid application layout")
    if bus.read(8) != 0x56383001:
        raise RuntimeError("unexpected application ID")
    bus.write(0, 0)
    if bus.read(4):
        raise RuntimeError("reset failed")
    words = list(struct.unpack(f"<{len(blob)//4}I", blob))
    for i, word in enumerate(words):
        bus.write(RAM + 4*i, word)
    for i, word in enumerate(words):
        if bus.read(RAM + 4*i) != word:
            raise RuntimeError(f"upload mismatch at word {i}")
    bus.write(0, 1)
    for _ in range(polls):
        status = bus.read(4)
        if status != 1:
            break
    else:
        bus.write(0, 0)
        raise TimeoutError("application timeout")
    if status != 2:
        raise RuntimeError(f"bad application status {status:08x}")
    for i, value in enumerate(expected):
        actual = bus.read(RAM + offset + 4*i)
        if actual != (value & 0xffffffff):
            raise RuntimeError(f"result[{i}] = {actual:#x}, expected {value}")
