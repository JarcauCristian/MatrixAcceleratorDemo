# V80 SoC static verification

From a clean demo checkout on Linux, use Git, GNU Make, Python 3.10+
and [Bender 0.30.0](https://github.com/pulp-platform/bender/releases/tag/v0.30.0).
Use a workspace path without whitespace. The x86-64 Linux release archive
used here has SHA-256
`bf70e0154e8879eed52010e717417622144682d79df216d573032105eb4381b7`.
Version 0.32.1 crashed during startup on the initial development host.

```sh
# Omit this export if bender 0.30.0 is on PATH.
export BENDER=/absolute/path/to/bender
make v80_sources
python3 -B tests/test_v80_sources.py
uv run --no-project --with pyslang==12.3.0 make v80_elaborate
uv run --no-project --with pyslang==12.3.0 python3 -B tests/test_v80_guards.py
```

With `pyslang==12.3.0` available to `python3`, use `make v80_elaborate`
directly. The first run needs access to the repositories in
[`rtl.lock`](../../scripts/v80/rtl.lock). A sibling clone containing the
exact revision can supply Git objects. Uncommitted sibling changes are
excluded. Dependencies are shallow, detached checkouts under
`runs/v80/ips/<package>-<commit>`. For a revision mismatch or dirty cache,
inspect and move the reported directory aside before retrying.
`Bender.local` in the temporary generation directory produces the expected
override warning W02. Avoid parent-directory Bender overrides.

`runs/v80/soc.f` contains absolute paths. Regenerate it after moving a
checkout. The [source decision](../decisions/002-v80-sources.md) describes
the simulation-only RAM adjustment and excluded files.

## Acceptance and limits

The initial local run selected 399 distinct source files. The test checks
input paths, required modules, the RAM adapter and double-frequency define.
The elaboration target checks `soc_tb.i_dut.i_core` for CVA6, CORE-V-XIF
and the matrix accelerator. It reads `XLEN=64` and `CvxifEn=1` from
the instantiated CPU's packed `CVA6Cfg` parameter: the interface can
still exist when the CPU has disabled offload. It verifies a 64-bit XIF register read,
256-bit core AXI and the 1024 × 1024, 2 × 4 bank PRF parameters.

The negative tests exercise a temporary configuration with offload disabled
and links to legacy `src/ips` inputs. Both conditions must fail validation.
Reject resolved legacy paths even though the demo's `src` directory is an
allowed source root. This keeps local IP checkouts outside the pinned list.

The initial analysis reported zero errors and 20 warnings:

| Count | Diagnostic | Follow-up |
|---:|---|---|
| 13 | `$fatal` finish argument | Review upstream verification helpers |
| 1 | Unreachable AXI assertion sequence | Check active AXI configuration |
| 4 | Unconnected `mask` outputs | Exercise DMA and Newton tails |
| 1 | FFT vector literal overflow | Keep FFT outside the validated subset |
| 1 | Control counter port coercion | Check timer reads in SoC simulation |

This checks static hierarchy and parameters only. It does not link the
DPI loader, execute firmware, model hardware timing, or exercise the board.
The next functional check is an RV64 boot with explicit pass, fail and
timeout signals, using a stack within the simulated RAM.
