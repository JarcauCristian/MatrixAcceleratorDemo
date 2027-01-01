# Standalone INT32 accelerator verification

From the demo root, use Bender 0.30.0, Python 3.10+, Verilator 5.032
and a C++ compiler. Run:

```sh
make v80_polymem v80_accelerator
```

`scripts/v80/simulate.py` extracts simulation inputs from the pinned
`runs/v80/soc.f`. The [PolyMem test](v80-polymem.md) checks two read
ports, lane masks and bank addressing. `v80_accelerator` builds three
further benches. Each writes its source list and executable under
`runs/v80/<name>/`. The runner requires a successful exit and an explicit
pass line. Enable the same GNU and Python environments as in the
[firmware](../decisions/004-v80-smoke-image.md) and
[elaboration](v80-elaboration.md) procedures for the combined regression:

```sh
make v80_elaborate v80_isa v80_reproduce v80_polymem v80_accelerator
python3 -B -m unittest discover -s tests
```

## What ran

1. `splitter_tb` compares the registered vector lanes against bit
   extractions from a 256-bit pattern. Four byte batches, two halfword
   batches and one word batch per signedness give 112 checks.
2. `dma_tb` requests 52 bytes starting at `0x400000fe0`, accepting
   data before addresses. It checks both single-beat bursts and the
   32-byte and 20-byte write strobes.
3. `accelerator_tb` instantiates `matrix_accelerator` with its decoder,
   controller, execution units, DMA and eight-bank PolyMem. The testbench
   supplies 64-bit XIF operands and a 256-bit AXI responder. It replays
   the ten matrix instruction words from Phase 1's `add.dump`, then
   issues `v2dmul.vv x2,x0,x1` and another store. No reset occurs between
   instructions. The testbench supplies the CPU operands directly; it
   does not fetch or execute the ELF.

The firmware inputs are `A[i] = 3*i - 97` and `B[i] = 29 - i`. Compare every
accepted write lane against `2*i - 68` for addition and the eight-term
row-by-column dot product for multiplication. Store results use the same
address. Each run checks the result IDs, both read bursts, the write
addresses, full strobes, last beats and completion after responses.
AXI and XIF stability assertions run under `--assert`. A watchdog fails
after 3,000 core cycles; the runner also enforces a 30-second timeout.

| Schedule | What changes |
|---|---|
| Default | The responder accepts the write address before data. |
| `+early` | Accept all eight data beats before the address. |
| `+split` | Move the store to `0x400000f80`. Accept the first response and next address together at the 4 KiB boundary. |
| `+stall` with each of the above | Delay addresses, insert read gaps, stall write beats and delay B. Hold XIF results for three cycles and present the second request while the first result waits. |

Athena passed all six schedules: 12 commands, 16 read beats, 16 write
beats, 64 sums and 64 products per run. Each split run used four write
responses, the others two. Run each schedule on both the firmware pair
and a second pair (`+pattern`), giving 12 runs and 1,536 comparisons.
The second pair uses `(i*i+17*i+9)%113 - 57` and `(3*i*i+7*i+11)%127 - 64`.
All 64 dot products are distinct. A temporary fault fixing the second
product column at −1008 passed with the firmware pair. The new pair
caught it at index 1, where the expected value is 5137.

## Accelerator changes and limits

The accelerator fork records the [read reset](https://github.com/JarcauCristian/MatrixAccelerator/commit/1acf77869105aedb8b91b62ad9daff712209c76c),
[simulator compatibility](https://github.com/JarcauCristian/MatrixAccelerator/commit/019505d9dc610cc732159c2c4b01a1bc1eb3e53b),
[XIF result hold](https://github.com/JarcauCristian/MatrixAccelerator/commit/c6074946e1fb692837e6e8393fc9fd2a65699a0e)
and [DMA burst fixes](https://github.com/JarcauCristian/MatrixAccelerator/commit/3d954c588999c21be4bcfaf11e7dc055e3c56854).
The earlier decoder changed the pending ID during a stall. The DMA
lost WLAST on early data and timed out on simultaneous AW/B. Each
failure was reproduced before the corresponding change.

The standalone builds retain nonfatal warnings, including upstream
width conversions, PolyMem latch and assignment diagnostics, disconnected
mask outputs, an implicit FFT signal and shifter optimization warnings.
The tests cover successful, aligned transfers with one ID and synchronous
core/AXI clocks. Error responses, speculative issue, arbitrary shapes,
independent clocks, CPU visibility, synthesis, timing and board operation
remain open. The next integration test must check firmware status and
all 64 output words in system RAM.

The pinned CVA6 driver presents register data with the issue request
and ignores `register_ready_i`. The bench holds the request and data
until `issue_ready`. The decoder can assert `register_ready` earlier,
so the result stability fix does not establish independent register
handshake support. A client that withdraws operands before issue
acceptance needs separate validation.
