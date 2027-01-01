# GNU matrix encoding and decoder verification

Use the [GNU build](../decisions/003-v80-toolchain.md), Bender 0.30.0,
Python 3.10+ and Verilator 5.032 with a C++ compiler. Run `make v80_isa`
from the demo root. The target regenerates the [pinned simulation inputs](v80-elaboration.md).
It requires the custom assembler and objdump, and can run before GCC finishes.

`scripts/v80/check_isa.py` assembles 45 instructions covering all 37
mnemonics in the selected binutils. It checks numeric disassembly, including
registers and signed offsets. It emits the actual words and expected
encodings using `ma_pkg` constants into `runs/v80/isa/vectors.svh`.
The original disassembly is in `runs/v80/isa/vectors.dump`.

The Verilator bench instantiates the pinned `ma_decoder` with a 64-bit XIF.
It checks acceptance, requested scalar registers, no scalar writeback,
decoded fields and delivery of operands. DMA address tests use a base
above 4 GiB and offsets −2048, −32, 0, 32 and 2047. This exercises address
formation only. The decoder resets between vectors; completion stalls,
concurrent transactions and actual DMA transfers require separate tests.

| Assembled class | Vectors | Expected decoder behavior |
|---|---:|---|
| Definitions and locations | 10 | Accept, request both operands |
| Load and store | 10 | Accept, request base register |
| Vector-vector | 9 | Accept, no scalar operands |
| Vector-scalar | 8 | Accept, request second operand |
| FFT and IFFT | 2 | Accept as VS; controller expects VV |
| Complex multiply and NTT variants | 6 | Reject: no matching decoder function |

Four further raw words check an unrelated opcode, reserved definition and
two reserved instruction classes. The server passed all 45 round trips and
49 decoder checks. The decoder invocation disables only `UNSIGNED` (the
existing `0 <= funct7` comparison) and `SYMRSVDWORD` (the XIF member named
`register`). Neither warning setting applies to the SoC elaboration target.

**Scope:** decoder acceptance does not prove execution support. Keep FFT,
IFFT, complex multiply and NTT outside workloads. Division is also excluded
from FPGA claims because its Vivado datapath is disabled. See the
[accelerator decision](../decisions/002-v80-sources.md).
