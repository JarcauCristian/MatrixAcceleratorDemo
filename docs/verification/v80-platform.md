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

Block-design validation alone cannot establish that the routed design
meets timing. Warnings from the base design include NoC address ranges,
interface user widths and HBM reference-clock metadata. Review their
impact before deployment. The target never generates a programming image,
connects to a device or changes a driver.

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
