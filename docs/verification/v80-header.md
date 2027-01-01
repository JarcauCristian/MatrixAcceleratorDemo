# Matrix C interface checks

Run `python3 tests/v80/check_header.py` with `V80_RISCV` pointing to the
[custom compiler prefix](../decisions/003-v80-toolchain.md).

GCC 13.2 at `-O2` exposed three problems in `ImtMatrixAccelerator.h`:

- The unsigned 16-bit definition emitted `v2ddef16`. Use `v2ddefu16` and
  check all six signed and unsigned definition macros.
- An input-only memory operand for a matrix load described a single
  element when given `in[0]`. GCC dropped a store to `in[1]` before DMA.
- An input-only operand for a matrix store let GCC return a cached constant
  for `out[1]` after the accelerator had potentially overwritten it.

Keep the offsettable address constraint. Mark the store destination as a
writable output and use a `memory` clobber on both transfers because only
the accelerator descriptor knows the complete extent. Callers must pass
an array or first-element lvalue, e.g. `buffer[offset]`, with sufficient
storage. The clobbers can limit optimization and do not provide CPU cache
coherence or order AXI transactions.

All three generated-assembly regressions failed before the correction and
passed afterward. The existing load/store, arithmetic, large-matrix and
accelerated guided-filter C translation units compiled. `large_matrix.c`
still warned about an implicit declaration of `printf` when built alone.
