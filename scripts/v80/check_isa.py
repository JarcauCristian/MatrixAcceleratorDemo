"""Round-trip GNU matrix instructions and simulate the resulting words."""

import os
from pathlib import Path
import re
import subprocess


BUILD = Path("runs/v80")
OUT = BUILD / "isa"
PREFIX = Path(os.environ["V80_RISCV"]) / "bin/riscv64-unknown-elf-"


def vectors():
    # mnemonic, RTL instruction class, RTL function (or unsupported number), accept
    for suffix in ("8", "u8", "16", "u16", "32", "u32"):
        dtype = ("UINT" if suffix.startswith("u") else "INT") + suffix.lstrip("u")
        yield "v2ddef" + suffix, "DEFINE", dtype, True
    for org in ("rect", "row", "col", "trect"):
        yield "v2dloc." + org, "DEFINE_POLY", org.upper(), True
    for offset in (-2048, -32, 0, 32, 2047):
        yield "v2dld", "LOAD", offset, True
        yield "v2dst", "STORE", offset, True
    for mode, ops in (("VV", "add sub cnv nw div mul smul bc_l bc_r"),
                      ("VS", "add sub nw div sll srl sra mul")):
        for op in ops.split():
            yield f"v2d{op}.{mode.lower()}", mode, "NEWTON" if op == "nw" else op.upper(), True
    # The decoder accepts these as VS, but the controller expects VV.
    for op in ("fft", "ifft"):
        yield "v2d" + op, "VS", op.upper(), True
    for op, mode, number in (("cm.vv", "VV", 49), ("cmc.vv", "VV", 50),
                             ("ntt_r", "VS", 14), ("ntt_c", "VS", 15),
                             ("intt_r.vs", "VS", 17), ("intt_c.vs", "VS", 18)):
        yield "v2d" + op, mode, number, False


def generate():
    cases = list(vectors())
    assembly = []
    for name, mode, function, _ in cases:
        operands = f"x7,{function}(x11)" if mode in ("LOAD", "STORE") else "x7,x11,x19"
        assembly.append(f"{name} {operands}")
    obj = OUT / "vectors.o"
    subprocess.run([f"{PREFIX}as", "-march=rv64im_zicsr", "-mabi=lp64", "-o", obj],
                   text=True, input="\n".join(assembly) + "\n", check=True)
    dump = subprocess.check_output([f"{PREFIX}objdump", "-d", "-M", "numeric,no-aliases", obj],
                                   text=True)
    (OUT / "vectors.dump").write_text(dump)
    rows = re.findall(r"^\s*\w+:\s+([0-9a-f]{8})\s+(\S+)\s+(\S+)", dump, re.M)
    reads = {"DEFINE": 3, "DEFINE_POLY": 3, "LOAD": 1, "STORE": 1, "VV": 0, "VS": 2}
    checks = []
    for case, source, (hexword, mnemonic, operands) in zip(cases, assembly, rows, strict=True):
        name, mode, function, accept = case
        if source != f"{mnemonic} {operands}":
            raise SystemExit(f"{source} disassembled as {mnemonic} {operands}")
        if mode in ("LOAD", "STORE"):
            upper = f"12'h{function & 0xfff:03x}"
        else:
            func = f"ma_pkg::{function}" if accept else f"7'd{function}"
            upper = f"{func}, 5'd19"
        expected = f"{{{upper}, 5'd11, ma_pkg::{mode}, 5'd7, 7'h2b}}"
        checks.append(f"if (32'h{hexword} !== {expected}) $fatal(1, \"encoding: {source}\");")
        checks.append(f"check_word(32'h{hexword}, 1'b{int(accept)}, 2'd{reads[mode]});")
    # Reject an unrelated opcode and reserved definition and instruction classes.
    for word in ("00000013", "0c00002b", "0000602b", "0000702b"):
        checks.append(f"check_word(32'h{word}, 1'b0, 2'd0);")
    (OUT / "vectors.svh").write_text("\n".join(checks) + "\n")
    print(f"GNU round trips: {len(cases)} vectors, {len(set(c[0] for c in cases))} mnemonics",
          flush=True)


def simulate():
    listing = (BUILD / "soc.f").read_text().splitlines()
    files = []
    for name in ("ma_pkg.sv", "riscv_pkg.sv", "core_v_xif.sv", "posedge_detector.sv",
                 "ma_decoder.sv"):
        # CVA6 has a different riscv_pkg.sv; select the accelerator's package.
        matches = [line for line in listing if line.endswith("/" + name)
                   and ("/ips/matrix_accelerator-" in line or "/ips/core_v_xif-" in line)]
        if len(matches) != 1:
            raise SystemExit(f"Expected one pinned {name}, got {matches}")
        files.extend(matches)
    # ma_decoder compares unsigned funct7 >= 0; XIF uses the C++ name "register".
    subprocess.run(["verilator", "--binary", "--timing", "--top-module", "decoder_tb",
                    "--Mdir", OUT / "obj", f"-I{OUT}", "-Wno-UNSIGNED", "-Wno-SYMRSVDWORD",
                    *files, "tests/v80/decoder_tb.sv"],
                   check=True)
    subprocess.run([OUT / "obj/Vdecoder_tb"], check=True, timeout=15)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    generate()
    simulate()
