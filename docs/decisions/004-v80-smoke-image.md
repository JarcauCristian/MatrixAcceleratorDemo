# 004: Start with a self-checking RV64 matrix addition image

Use `make v80_firmware` for the first 8 × 8 signed INT32 addition image.
It exercises definitions, placement, two DMA loads, a vector addition
and one store before attempting systolic multiplication. The hardware
acceptance test remains matrix multiplication.

## Boot and memory contract

`apps/v80/onchip.ld` follows the non-HBM address map in
`src/includes/soc_parameters.svh`. The entry point and `_start` coincide
with the boot address `0x400000000`. The initial stack pointer is
`0x400500000`, the exclusive end of 5 MiB RAM. The linker reserves at
least 16 KiB below that pointer. Code and buffers align to the 32-byte
RAM word. The binary contains a single file-backed executable segment;
the startup loop clears BSS, including three 256-byte matrices. Initialized
writable data is deliberately unsupported by this smoke-image layout.

Use the [custom GNU compiler](003-v80-toolchain.md) with no runtime
startup or standard libraries. Disable relaxation and small-data addressing
so startup needs no global pointer. Set a trap vector and disable the
pinned CVA6 data cache via machine CSR `0x7c1` before filling the matrices.
Fence before the first load and after the store. DMA completion and CPU
visibility still require functional verification.

The CPU checks each result against `2*i - 68`, with `i` in 0 through 63.
Firmware writes a status to `0x50000002`, fences, then writes `0xff`
to `0x50000000`. Byte 1 remains available for the timer.

| Status byte | Meaning after the stop byte is observed |
|---|---|
| `0` | All 64 values matched |
| `1`–`64` | First failing index plus one |
| `0xfe` | Machine trap |

The legacy testbench watches only the stop byte. A functional runner must
read the status, fail on timeout, and compare stored data independently.
Do not treat `$finish` alone as success.

## Reproducibility

`make v80_reproduce` builds twice and compares the ELF and flat binary.
The startup `.file` directive fixes the ELF symbol table's source name;
without it the linker recorded a different temporary object name each time.
The server compared two separate installations built from the pinned
sources. Both produced the following files under `runs/v80/firmware/`:

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `add.elf` | 5728 | `d169f56621a6b3cb1c09a8d8f6869eb6d9d2480030502b840dfe98a9b200c4b8` |
| `add.bin` | 320 | `c8a15d4d3c81c50dc44df76e3ff3691929b2f7d903ef305206d9adba3090fc82` |

Inspect `add.map` and `add.dump` for addresses and disassembly. Each build
runs [the C macro regressions](../verification/v80-header.md) and checks
the ELF class, architecture, entry, segment bounds, stack, buffer placement,
binary contents and ten custom instruction mnemonics.

This is build evidence only. A preliminary Verilator 5.032 full-SoC lint
probe rejected deprecated pad gate primitives. Omitting that unused source
exposed missing debug-test interfaces, and omitting the debug test too
triggered an internal Verilator fault. Those experimental omissions are
absent from the committed file list. The [decoder simulation](../verification/v80-isa.md)
and static SoC elaboration are separate checks. No full-SoC run or FPGA
programming is implied by these results.
