# Eight-bank PolyMem simulation

Run `make v80_polymem` with Bender 0.30.0, Python 3.10+, Verilator
5.032 and a C++ compiler. This selects the accelerator and memory sources
from the [simulation list](v80-elaboration.md), including the generated
behavioral RAM. `runs/v80/polymem/inputs.f` records the subset. The
accelerator at `1acf7786` explicitly resets both dimensions of the
unpacked read array, which previously failed Verilator elaboration.

The test drives `ma_memory` with the default 1024 × 1024 32-bit array
and 2 × 4 banks. The 20 ns core and 10 ns memory periods use the relative
phase from `soc_tb`: fast rising edges are 5 ns after each core transition.
After the reset check, each write supplies eight distinct coordinate tags.
The test reads a row and a column together and checks both after the
registered output capture, 26 ns from the launching core edge.

On Athena, 144 paired reads passed 2,304 lane comparisons. The original
tiles start at (0,0), (1016,1016) and (17,35). Fourteen additional tiles
differ from the origin in one row or column bit (3 through 9). Write all
tiles before reading any so aliases cannot hide behind immediate reads.
Read the offset tile again after inverting lanes 0, 1, 4 and 7 with
asymmetric mask `0x93`. In temporary RTL copies, forcing row bit 9 low
or reversing the mask wiring escaped the original test. The extended
test rejected both at (0,0) and (17,36), respectively.

The simulator prints upstream diagnostics without treating warnings as
fatal. These include width conversions, inferred latches in `agu_block`
and a nonblocking combinational assignment in `crossbar_read` that
Verilator treats as blocking. Assertions and errors remain fatal. Results
apply to this behavioral model and phase relationship. They do not cover
same-address write collisions, FPGA primitives or physical clock timing.
