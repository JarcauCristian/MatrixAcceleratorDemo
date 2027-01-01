# 002: Pin the first RV64 simulation baseline

Status: selected for static elaboration. Firmware execution remains unverified.

`Bender.lock` in the legacy demo uses local IP paths and an older accelerator.
Keep that flow intact and use [rtl.lock](../../scripts/v80/rtl.lock) for
the V80 simulation target. Its 11 rows give the package, exact commit and
repository. Start from the demo lock at `17c43377d025bac693b8584f39f917d8f97f19ce`
with the following choices:

- CVA6 `e6867b8f` (18 July 2025) exposes all 21 named parameters used by the
  subsystem. At `b932a46b` only three remain overridable under the same
  names. Keep the CPU upgrade separate from the board migration.
- Use the accelerator at `e66b66cf` with the
  [manifest correction](https://github.com/JarcauCristian/MatrixAccelerator/commit/a7903e54b955e84ebceaaa49579fbba6075bb43f).
  It includes Newton and broadcast support and uses an 8 × 8 array.
  The legacy demo pin `e502e861` used 8 × 32. Account for that difference
  when comparing measurements. Repin to the upstream fix after review.
- PolyMem `e8f0646d` has the same RTL as `430fdcea` on `refactoring`.
  Keep the upstream checkout unchanged. GitLab currently restricts forks
  and merge requests. Any upstream correction requires maintainer access.
- Use the canonical OpenHW Foundation repository URLs for CVA6 and CVFPU.
  The processor and floating-point dependency commits are unchanged.

For firmware the candidate is `MA-riscv-gnu-toolchain` at
`44c779a14a0b4592a1860648adb3eda46de1d109` with binutils
`4bcd183175a1db022dcec436bdccfd67084094db`. The legacy `toolchain/gcc`
gitlink remains at `d797112a`. Neither toolchain is built by the RTL targets.
Check the assembler encodings against the decoder before using the candidate
to validate workloads. Exclude FFT and division from initial hardware claims.

## Simulation inputs

Bender 0.30.0 omitted dependencies whose manifest names differed from the
keys in the demo and accelerator. Temporary manifests use `cva6`,
`core_v_xif` and `polymem` in place of `ariane`, `cv_x_if` and `poly_mem`.
Pin every dependency with a local path override. Exclude the historical
`src/ips` directory and run Bender in local mode after fetching the commits.
The `cv32a6_imac_sv0` target supplies CVA6's default configuration package;
the subsystem overrides it with `ma_cva6_config_pkg` for RV64.

The simulation list excludes three specific files:

| File | Reason |
|---|---|
| PolyMem `m_row_col.sv.bak` | Repeats `m_row_col.sv` |
| common_cells `src/deprecated/sram.sv` | Conflicts with CVA6's `sram` |
| AXI `src/axi_test.sv` | Unused test package formats a queue with `%h`, rejected by slang |

The behavioral `true_dual_one_clock.sv` writes one array from two
`always_ff` processes, violating the single-writer rule. For this simulation
list only, generate a copy under `runs/v80/` replacing both
`always_ff @(posedge clk)` headers with `always @(posedge clk)`. Keep
the nonblocking assignments, enables and clocks intact. The source test
compares the complete generated model to this exact transformation.
This does not define simultaneous writes to the same address. Test for
collisions, read latency and agreement with the Vivado XPM configuration
before accepting the memory behavior. Never use `soc.f` for synthesis.
