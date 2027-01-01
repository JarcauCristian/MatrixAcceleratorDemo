# Offline V80 platform candidate

The [platform decision](../decisions/001-v80-soc.md) is conditional on
the actual card's firmware. This project tests integration against a
specific **reference design**. It does not identify the image on Athena.

## Reproduce the block design

Use the [synthesis environment](v80-synthesis.md) and a separate, pristine
checkout of AMD's [AMR Vivado designs](https://github.com/Xilinx/amr_vivado_designs/tree/fb12f13808b70adaf002a3f2a25c85434cbd3643/alveo_v80/platforms/v80_base):

```sh
export V80_AMR="$HOME/v80-soc/build/amr-reference"
# Once, for a new checkout:
git init "$V80_AMR"
git -C "$V80_AMR" fetch --no-tags --depth=1 \
    https://github.com/Xilinx/amr_vivado_designs.git fb12f13808b70adaf002a3f2a25c85434cbd3643
git -C "$V80_AMR" checkout --detach FETCH_HEAD
make v80_platform
```

Vivado 2026.2 creates the project in `runs/v80/platform/project`.
Regeneration replaces the generated project. Do not edit that directory
or run the target while implementation is active. The script uses V80
board part 2.0, AMD's segmented configuration, management design and
constraints. It preserves PF0 and the PF1 GPIO. A second PF1 SmartConnect
output feeds the application through a 23-bit address, 32-bit AXI4-Lite
module reference. SmartConnect handles the 100 MHz to 50 MHz crossing.
The clock wizard requests 50 MHz and 100 MHz with a 180° shift on the
100 MHz output. Select `PHASESHIFT_MODE=WAVEFORM` so the analyzer uses
the first memory edge after the core edge. With the wizard default
`LATENCY`, the placed checkpoint showed two zero-phase waveforms and
a 5 ns pin delay. Core-to-memory hold slack was -5.523 ns. Changing only
the mode in memory made hold +4.477 ns and setup -3.599 ns. Implementation
must account for the actual setup window from the start. No false path
or multicycle exception is appropriate for this interface.

The wizard lock and the platform peripheral reset feed the
application reset controller. The standalone clock XDC is excluded.

| Candidate address | Use |
|---|---|
| PF1 BAR0 | AMD DMA function; leave untouched |
| PF1 BAR2 + `0x20000` | Existing 4 KiB test GPIO |
| PF1 BAR2 + `0x800000` | Start of the new 8 MiB application segment |
| NoC `0x020200800000` | Same segment in `cips/CPM_PCIE_NOC_1` |

The address decoder selects the aligned segment. The wrapper zero-extends
the low 23 bits to the [local protocol](v80-application.md). The four FPD
CCI address spaces exclude this segment. HBM remains part of AMD's base
design; the application uses its own on-chip RAM.

`make v80_implement` regenerates the project, routes at 180°, then
applies the [final memory phase](#final-memory-phase) to a separate
checkpoint. Inspect the logs, timing, unconstrained paths, clock
interactions, CDC, bus skew, routing and design rule reports in
`runs/v80/platform`. Also inspect `route_report_methodology_0.rpt` in
`project/v80_base.runs/impl_1` for LUT-driven asynchronous resets,
including the array and result shifters. Audit the reported crossing
paths, segmented configuration clock use and FIFO collision assumptions
before board acceptance.
The route check rejects incomplete routes, routing errors and routed
DRC errors or critical warnings. Review implementation messages separately:
the reference pin and floorplan problems below are XDC messages and can
remain even when the DRC report has no errors.
The implementation check requires CPU registers and the expected minimum
number of UltraRAMs under the application RAM and accelerator hierarchy.
It derives the two clocks from actual RAM pins, checks periods and phase,
requires timed paths in both directions and rejects unclocked registers,
unconstrained application endpoints or negative global setup/hold slack.
`check_timing -verbose` on the optimized platform identified 56
constant-clock pins on the CIPS CPM GT quads 2 and 3. The coverage check
recognizes only those specific 56 pins or zero unconstrained endpoints.
It adds no timing exceptions. The SMBus SCL/SDA ports have no external
input/output delays in this reference design. Review the system-level
requirements for those ports before deployment.
If Vivado renames or transforms the expected hierarchy, investigate the
result rather than bypassing these checks.

Exercise the [coverage checks](v80-synthesis.md#timing-coverage-controls)
separately on the application checkpoint.

Block-design validation alone cannot establish that the routed design
meets timing. Warnings from the base design include NoC address ranges,
interface user widths and HBM reference-clock metadata. Review their
impact before deployment. Neither target generates a programming image,
connects to a device or changes a driver.

### Reference constraints requiring board verification

The pinned `impl.xdc` has placement and reset selectors under `top_i`
that match no cells in `v80_base_wrapper`. The pinned `impl.pins.xdc`
requests HBM reference-clock P/N on N18/N19 and N38/N37. The Vivado
2026.2 HBM macros instead place P/N on N19/N18 and N37/N38, respectively
(`Vivado 12-1411`). Compare `place_report_io_0.rpt` in the implementation
run with the board schematic and confirm the constraints with AMD before
using this platform. The application does not access HBM, but the
reference platform includes both controllers. Retain the original
constraints and diagnostics until the conflict is resolved.

### Athena routing trials

Vivado 2026.2 `Performance_Auto_3` on `xcv80-lsva4737-2MHP-e-S`,
with 50/100 MHz clocks and 180° memory phase:

| Design | Fully routed nets | Worst setup | Worst hold |
|---|---:|---:|---:|
| Initial RTL (`716a1f9`), latency mode | 226,216 | +0.976 ns | -5.431 ns |
| Corrected RTL (`a9bc087`), waveform mode (`c366a3f`) | 226,152 | -0.138 ns | 0.000 ns |

Both routed without routing errors. The first run failed hold at 6,415
endpoints. The second failed setup at 187 core-to-memory endpoints (total
negative slack -10.180 ns). The worst path runs from the vector unit
read-address register to a PolyMem UltraRAM cascade enable. The return
direction had +1.402 ns setup slack. The second implementation used
71,492 LUTs, 49,019 registers, 40 block RAM tiles, 288 UltraRAMs and 277
DSP slices. Post-route counts include the reference platform and netlist
optimization; compare them separately from application synthesis.

### Final memory phase

Post-route physical optimization at 180° still missed setup by 0.056 ns.
`finish_route.tcl` opens the original route, verifies the 5 ns window,
then changes the **actual PF1 MMCM** `CLKOUT1_PHASE` to 204°. This
transfers two 3 GHz VCO cycles (0.667 ns) from the memory-to-core setup
window to the core-to-memory window. Frequencies remain 50/100 MHz. Rising
memory edges occur 5.667 and 15.667 ns after the core edge. The application
testbench exercises that final relationship with both RAM models.

Only `runs/v80/platform/candidate.dcp` contains this change. The project,
its `impl_1` route and the standalone synthesis estimate retain 180°.
To repeat the last step on a known route in a fresh Vivado process:

```sh
(cd runs/v80/platform && vivado -mode batch -nojournal -log finish.log \
    -source ../../../scripts/v80/finish_route.tcl)
```

Check `before_shift.rpt` against `routed_timing.rpt` and require exit
zero and the final `PASS` line. The Athena candidate had +0.529 ns
core-to-memory setup slack, +0.735 ns in reverse, minimum global hold
slack 0.000 ns and zero failing setup, hold or pulse-width endpoints.
All 226,152 routable nets were connected. All five bus-skew constraints
passed. Two CDC-6 warnings on SmartConnect data transfers remain. Review
them and the reference constraints above before considering deployment.
This checkpoint is an offline implementation result. It cannot program a card.

## Physical acceptance gate

On Athena, `lspci -Dnnk -d 10ee:` showed only `0000:01:00.0` (`10ee:50b4`,
subsystem `10ee:000e`). Its only BAR was a disabled 256 MiB BAR0. The AMR
reference configures an 8 MiB PF0 BAR0 and a separate `10ee:50b5` function.
There was no bound management driver, AMI tool or visible USB JTAG adapter.
The matching PF0 ID cannot establish the firmware family or version.
Do not access PF0 as an application BAR.

1. Obtain the card owner's image record and supported management and
   recovery procedure. Check compatibility with Athena's kernel and the
   [AMD runtime release](https://github.com/Xilinx/amr/releases/tag/xilinx_v2026.2).
2. Verify the final shell, reset sequencing, clocks and routed timing.
   Obtain separate approval for any driver change, programming, flashing
   or reboot. Reserve the card exclusively.
3. Only on a confirmed matching deployment, verify PF1 identity, BAR
   map, access permissions and application ID. Provide ordered host
   accesses using the approved platform transport. Run both images with
   bounded timeouts. Record status, all 64 signed products, both addition
   passes and restart behavior against the exact image and source revisions.
