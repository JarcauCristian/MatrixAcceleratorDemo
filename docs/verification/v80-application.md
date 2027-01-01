# V80 application protocol and host verification

The boundary in [decision 001](../decisions/001-v80-soc.md) is a 32-bit
AXI4-Lite slave in the core clock domain. All addresses below are **local
byte offsets**. Never use them on a management function. The platform must
translate the address and supply the two related clocks and a reset with
synchronous release. The simulated core period is 20 ns; memory rising
edges occur 5 and 15 ns after each rising core edge.

| Offset | Access | Meaning |
|---|---|---|
| `0` | W | Full-word 0 aborts or clears; 1 starts when idle |
| `4` | R | Bit 0 running, bit 1 done, bits 15:8 saved firmware status |
| `8` | R | Application ID `0x56383001` |
| `0x10000` to `0x50ffff` | RW | 5 MiB RAM, aligned words with byte write enables |

During upload and after completion the SoC is in reset. RAM retains
its data. Only the running SoC has access during execution. Host RAM
access during execution, repeated start while busy, invalid addresses,
and partial control writes return SLVERR. AW and W are captured separately.
One read response and one write response may be outstanding. Serialize
transactions in software and read back the upload before starting.
Write eligibility is sampled when the last of AW and W is accepted.
A request completed on the stop edge still sees the running SoC. A
full-word abort is always allowed.

Firmware uses the [same status and stop protocol](v80-boot.md) for both
programs. A stop with no prior status write reports `0xff`; a trap reports
`0xfe`; failures 1–64 identify the first mismatch. Require the exact status
word `2`, then compare all 64 little-endian results. The host must have
exclusive ownership; abort resets the processor and accelerator together
and does not preserve in-flight transactions. Use only on-chip memory.
The unused UART endpoint responds with SLVERR.

## Reproduce

Use the [boot environment](v80-boot.md) with Bender 0.30.0, GNU RV64
tools, GNU `timeout` and Verilator 5.054. Run from the repository root:

```sh
make v80_app_test
```

`v80_mul` builds a separate 416-byte program. It fills two signed matrices,
uses two `v2dld`, one `v2dmul.vv` and one `v2dst`, then checks the result
using scalar dot products. The pinned image uses output offset `0x3a0`;
the original addition program uses `0x340`. The two inputs to multiplication
at row-major index `i` are `(i*i+17*i+9)%113-57` and
`(3*i*i+7*i+11)%127-64`. The 64 products are distinct, from 5557 at
index 0 to -4157 at index 63. Keep the data cache disabled.

1. `tests/v80/app_tb.sv` exercises split AW/W in either order, delayed
   responses, partial writes, independent words separated by 4 MiB,
   both ends of RAM, busy access rejection and
   add → multiply → add. It loads and reads back the images through the bus
   and uses ELF symbols to locate results. It observes the stop byte only
   to align two rejected writes (RAM overwrite and start) with completion.
   It has no internal RAM access.
2. `scripts/v80/host.py` validates binary digests, controls the application
   and checks all outputs independently. `tests/v80/host_check.py` connects
   it to a second run of the bus model via standard I/O. It requires a
   bounded timeout, trap, missing status, firmware failure and corrupted
   last word to be detected before another add → multiply → add sequence.
   The test has both a poll limit and a process timeout. The trace in
   `runs/v80/app/trace_hart_0.dasm` belongs to the last run.

Both tests use the FPGA cache implementation from the pinned CVA6 checkout.
The default test uses behavioral PolyMem and the generic vector ALU. Run
the second target to select the Vivado ALU, DMA FIFO and PolyMem XPM
branches in Verilator:

```sh
export XILINX_VIVADO=/opt/Xilinx/2026.2/Vivado
make v80_xpm_test
```

This compiles `glbl.v` and the installed XPM CDC, FIFO and memory sources.
The source list under `runs/v80/app-xpm` uses a local include adapter to
disable `TARGET_VIVADO` just for `common_cells/unread.sv`: its Vivado
branch drives its own input, which Verilator rejects. This unused-pin
sink has no output. No vendor library or pinned source is edited.
These are two-state RTL tests with nonfatal warnings. No PCIe transport is
selected by these tests. A hardware transport must provide ordered,
bounded 32-bit accesses at a verified application aperture. Confirm the
image, addressing and exclusive ownership before accessing it.
