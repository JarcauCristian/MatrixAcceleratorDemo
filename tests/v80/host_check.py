"""Use the simulated AXI-Lite bus as the transport for the software host."""
from pathlib import Path
import struct
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/v80"))
from host import execute, load, RAM


class Bus:
    def __init__(self, process):
        self.proc = process

    def command(self, op, address, data=0):
        print(f"{op} {address:x} {data:x}", file=self.proc.stdin, flush=True)
        for line in self.proc.stdout:
            if line.startswith("BUS "):
                return int(line.split()[1], 16)
            print(line, end="")
        raise RuntimeError("model stopped before bus response")

    def read(self, address):
        return self.command(0, address)

    def write(self, address, data):
        self.command(1, address, data)


def main():
    images = {name: load(name) for name in ("add", "mul")}
    model = "app-xpm" if "--xpm" in sys.argv else "app"
    with subprocess.Popen(["obj/Vapp_tb", "+bus"], cwd=Path("runs/v80") / model, text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        bus = Bus(proc)
        try:
            for offset, word, diagnostic in [(0, 0x6f, "timeout"), (0x18, 0x100073, "fe"),
                                             (0x50, 0x13, "ff"), (0x120, 0x100513, "01"),
                                             (0x54, 0xfe08ae23, "result[63]")]:
                blob, addr, expected = images["add"]
                changed = bytearray(blob)
                struct.pack_into("<I", changed, offset, word)
                try:
                    execute(bus, changed, addr, expected, polls=1500)
                except (RuntimeError, TimeoutError) as error:
                    if diagnostic not in str(error):
                        raise
                    print(f"PASS: host rejected {offset:#x}: {error}")
                else:
                    raise AssertionError("faulty program passed")
                bus.write(0, 0)
                if bus.read(4) or bus.read(RAM) != struct.unpack_from("<I", changed)[0]:
                    raise AssertionError("failed to reclaim memory")
            for name in ("add", "mul", "add"):
                execute(bus, *images[name])
                print(f"PASS: software host {name} 64/64")
            bus.command(2, 0)
            if proc.wait(timeout=10):
                raise RuntimeError("simulator failed")
        finally:
            if proc.poll() is None:
                proc.kill()


if __name__ == "__main__":
    main()
