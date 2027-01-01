# V80 application synthesis

Use the [application tests](v80-application.md) first. On Athena start with
the normal login home for the Vivado licence and run from the demo root:

```sh
export BENDER="$HOME/v80-soc/tools/bender"
source /opt/Xilinx/2026.2/Vivado/settings64.sh
make v80_synth
```

The top is `v80_app`. The standalone subsystem has unbound AXI interface
parameters when it is a synthesis root; the SoC binds them to the intended
256-bit datapath. The application adds a 5 MiB single-owner RAM and the
external host interface. The device is `xcv80-lsva4737-2MHP-e-S`.

The Tcl flow consumes the pinned `soc.f` in source order without the
simulation defines, testbenches, verification packages or legacy pad cells.
It selects the original PolyMem template with `PRF_DOUBLE_FREQ`,
`TARGET_VIVADO` and `USE_ULTRA_RAM`. The simulation CVA6 cache wrapper
contains synthesis translate-off directives around its entire RAM. Using
it left 32 unresolved cells. Use `tc_sram_fpga_wrapper.sv` and
`SyncSpRamBeNx64.sv` from the same CVA6 revision. The application tests
use those two files too. Phase 3 keeps its original cache model.

## What counts as a build

Require exit zero and `PASS: synthesized v80_app`. The script rejects
unresolved cells, missing clocks, absent CPU, accelerator or RAM hierarchy,
and insufficient physical UltraRAM capacity for 9 MiB. A pre-existing
checkpoint is not evidence that the latest build passed. Under
`runs/v80/synth` inspect:

* `vivado.log`, `utilization.rpt`, `hierarchy.rpt`, `ram.rpt` for warnings,
  actual memory mapping, duplicate drivers and removed logic.
* `clocks.rpt` and `timing.rpt` for the two related clocks and paths in
  both directions. The original targets are 50 and 100 MHz, with a 5 ns
  separation. The PolyMem controller samples the core clock as data on
  the memory clock. Do not mark the domains asynchronous.
* `app.dcp` for the out-of-context netlist. Port delays and physical
  clock insertion are unknown until platform integration. There is no
  shell, PCIe traffic, pin assignment, NoC or HBM in this checkpoint.

Do not treat synthesis timing as timing closure. Inspect setup and hold
after implementation in the actual platform. Verify reset release and
the clock phase at the target pins before attempting board acceptance.

## Initial Athena result

Vivado 2026.2: 89,500 CLB LUTs, 44,062 registers, 40 block RAM tiles,
288 UltraRAMs and 277 DSP slices. Of the UltraRAMs, 160 implement the
on-chip RAM and 128 belong to the accelerator. CVA6 accounts for 32 of
the block RAM tiles. There were no unresolved cells, errors or critical
warnings. Review the noncritical warnings, including nested array reset
syntax in `ma_memory.sv`, unpipelined UltraRAM, unused or undriven nets
and inferred constant logic. Avoid simultaneous writes to a bank address.

Worst estimated setup slack was -0.539 ns (232 endpoints on core to
memory paths); worst estimated hold slack was -0.074 ns (four core
endpoints). The worst setup path starts in the matrix unit read address
generator and ends at a PolyMem UltraRAM. The worst hold path is in a
DMA FIFO reset synchronizer. No register lacked a clock; 106 inputs and
39 outputs lacked external delay constraints. No timing exceptions were
added to force a pass.

After the host completion fix (`a9bc087`), the same build used 89,494
CLB LUTs and 44,063 registers. RAM and DSP counts, failing endpoint
counts and worst slack were unchanged. The new checkpoint still requires
integrated timing verification.

## Timing coverage controls

After `make v80_synth`, run this check in a separate Vivado process:

```sh
(cd runs/v80/synth && vivado -mode batch -nojournal -log check.log \
    -source ../../../tests/v80/check_timing.tcl)
```

The test identifies the CPU and both RAM clocks from the netlist. It
then checks that an unconstrained application pin, an incorrect clock
phase, an incorrect period and a false path masking a clock crossing
are rejected. Vivado can return a path object with no slack for an
excluded path. The check requires numerical slack for both directions
and delay types. It never writes the modified constraints to disk.
Coverage can pass while the design still has negative slack.
