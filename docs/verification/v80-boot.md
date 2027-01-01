# Boot the RV64 matrix addition image in simulation

`make v80_soc` builds the [self-checking addition image](../decisions/004-v80-smoke-image.md)
and runs it on `matrix_accelerator_soc`. `make v80_soc_checks` also
executes six deliberately broken image copies and checks each diagnostic.
There is no FPGA or management driver dependency.

## Reproduce

Use the [elaboration environment](v80-elaboration.md), Python 3.10+ and
the [custom toolchain](../decisions/003-v80-toolchain.md). Keep Verilator
5.032 on PATH for the earlier decoder and standalone targets. It hit an
internal fault elaborating the full design, even after excluding unused
pad and debug test sources. The boot target uses Verilator 5.054
(`bbb60a403932a9f695cb6ff001ceb73de6ad9234`). To build it outside the
demo, with Git, autoconf, make, a C++ compiler, flex including
`FlexLexer.h`, bison, Perl and Python available:

```sh
export V80_SOC_VERILATOR_ROOT="$HOME/v80-soc/build/verilator-5.054"
git clone --branch v5.054 --depth 1 https://github.com/verilator/verilator.git "$V80_SOC_VERILATOR_ROOT"
(
    set -e
    cd "$V80_SOC_VERILATOR_ROOT"
    git rev-parse HEAD
    autoconf
    ./configure --prefix="$HOME/v80-soc/tools/verilator-5.054"
    make -C src -j12 opt
)
```

On Athena the source build already exists. From the demo root:

```sh
export V80_SOC_VERILATOR_ROOT="$HOME/v80-soc/build/verilator-5.054"
export V80_RISCV="$HOME/v80-soc/tools/rv64"
export BENDER="$HOME/v80-soc/tools/bender"
make v80_soc_checks
```

For the combined regression on Athena:

```sh
export PATH="$HOME/v80-soc/tools/sim/usr/bin:$PATH"
export VERILATOR_ROOT="$HOME/v80-soc/tools/sim/usr/share/verilator"
export PYTHONPATH="$HOME/v80-soc/tools/python314"
make v80_elaborate v80_isa v80_reproduce v80_polymem v80_accelerator v80_soc_checks
python3 -B -m unittest discover -s tests
```

The runner derives `runs/v80/boot/inputs.f` from `runs/v80/soc.f`,
retaining the pinned CPU, CORE-V-XIF, accelerator, DMA, PolyMem,
crossbar, RAM, UART model and control registers. It replaces the DPI
`soc_tb.sv` with `tests/v80/boot_tb.sv` and excludes `pad_functional.sv`
(unsupported PMOS primitives) and `dmi_test.sv` (missing `DMI_BUS_DV`).
Neither is instantiated by this non-JTAG simulation. The legacy file
list, VCU128 targets and dependency checkouts stay intact.

## What constitutes a pass

The validated 320-byte binary is the file-backed portion of `add.elf`.
Require the Phase 1 SHA-256 before building the model or creating fault
copies. A copy with an unconditional branch at offset `0x118` bypassed
the program's comparisons while still retiring every expected load.
The digest guard rejects this change even when all loaded values match.
Keep the positive run's `trace_hart_0.dasm` under `runs/v80/boot/`;
each fault run writes its own trace in temporary storage.
The runner packs ten little-endian 256-bit rows into `runs/v80/boot/add.hex`.
The bench loads `tc_sram.init_val` during reset; the SRAM model copies
it to live storage on the following reset clocks. Only the CPU executes
the startup loop, fills the matrices and issues instructions. The
simulation uses 20 ns core and 10 ns memory periods.

1. Observe the first CVA6 retirement at `0x400000000` and no exception.
2. Match all ten accepted XIF words in order, and one result with the
   correct ID per request. Definitions and placements precede the two
   DMA loads, vector addition and store.
3. Check both retirement slots for the 64 signed scalar load results,
   after the store completes. These are the only scalar loads in this
   image. Compare each sign-extended value with `2*i - 68`.
4. Require a write to status byte 2 before stop byte 0 in the control
   registers. Check `00` and `ff` after the stop write. A zero reset
   value cannot satisfy the write requirement.
5. Use the `result` symbol from `nm` (`0x400000340` here) to inspect
   64 words directly in live SRAM. Compare them independently of the
   CPU's loads. Require the exact pass record and a clean process exit.
   The watchdog is 100,000 core cycles; the process timeout is 60 seconds.

On Athena the first commit was cycle 79, the first XIF acceptance 1359,
the two loads 1419 and 1447, addition 1475, store 1494 and stop 2510.
Count rising edges after reset release. These include startup, input
generation, readback and status reporting. They are specific to this
model and image.

## Failures found during integration

The [decoder change](https://github.com/JarcauCristian/MatrixAccelerator/commit/bc43b6f28be20a1ad0ee74de162598f076ca31d9)
removes a blocking state update that raced the execution request. Both
the standalone and full models hung on the first definition with 5.054.
After that fix the original CVA6 accepted the first load before the
older fence retired and again after the fence flushed the pipeline.
The [scoreboard change](https://github.com/JarcauCristian/cva6/commit/894555227436f5b3f111c251c09fda91fca757d8)
is a single commit on historical CVA6 `e6867b8f`. It defers a single-issue
XIF request until older live entries retire. This can reduce overlap;
preserve the policy when comparing future performance measurements.

The fault tests change one verified instruction in each temporary copy:
a boot loop, an `ebreak` after trap setup, a missing status store, a
nonzero return, a jump past readback and a store that corrupts the final
word after the CPU checks it. The skipped loop originally escaped the
RAM and status checks. Counting retired load values detects it. The
last fault tests the independent SRAM check after successful readback.
Review the offsets and word constants when changing compiler or firmware.

## Limits

This is a two-state behavioral run of addition with data caching disabled.
Multiplication has [standalone coverage](v80-accelerator.md) only.
Verilator retains nonfatal diagnostics including width conversions,
out-of-range selections, inferred latches, multiple drivers and
combinational loops. Assertions are enabled subject to the source
list's existing `COMMON_CELLS_ASSERTS_OFF` and RTL guards. Static SoC
elaboration remains a separate check. This test does not establish
cache coherence, arbitrary XIF speculation, interrupt recovery, timing
closure, V80 resource fit, PCIe or physical board behavior.
