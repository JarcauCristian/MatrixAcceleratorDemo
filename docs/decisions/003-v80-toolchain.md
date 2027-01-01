# 003: Use the custom GNU bare-metal tools for the V80 smoke test

The legacy application makefile selects Clang, while the matrix mnemonics
live in a fork of GNU binutils. Keep the existing toolchain gitlink and
VCU128 build targets intact. Use `make v80_toolchain` for a separate RV64
GCC/Newlib build. The compiler calls the matching GNU assembler and linker
from its own prefix.

| Source | Git commit |
|---|---|
| MA-riscv-gnu-toolchain | `44c779a14a0b4592a1860648adb3eda46de1d109` |
| binutils | `4bcd183175a1db022dcec436bdccfd67084094db` |
| GCC | `c891d8dc23e1a46ad9f3e757d09e57b500d40044` |
| Newlib | `26f7004bf73c421c3fd5e5a6ccf470d05337b435` |

The [build script](../../scripts/v80/build-toolchain.sh) reads the three
gitlinks and their URLs from the pinned parent. It builds `newlib` for
`rv64im_zicsr`, `lp64`, `medany` with GDB, simulator and manual generation
excluded. These options keep the build independent of Linux, an FPU, and
unrelated submodules. Leave the host C++ standard to GCC's configure
scripts; forcing C++17 overrides libcody's C++11 probe.

## Reproduction

Use a Linux checkout without whitespace in its path. Install the upstream
build prerequisites, including GNU Make, Git, GCC/G++, flex, bison, gawk,
m4, zlib, GMP, MPFR and MPC headers and libraries. On a host with those
packages available:

```sh
unset V80_RISCV
V80_JOBS=4 make v80_toolchain
```

The target requires a fresh `runs/v80/gnu` directory. It refuses to overwrite
an existing build or install into an external prefix. For other V80 targets,
set `V80_RISCV` to the absolute installation prefix containing `bin/`, or
leave it unset to use `runs/v80/gnu/install`.

On the x86-64 Ubuntu build server, GCC 15.2 and zlib headers were available.
The remaining prerequisites were unpacked locally without system changes:

```sh
mkdir -p "$HOME/v80-soc/tools/debs"
(
  cd "$HOME/v80-soc/tools/debs" || exit 1
  apt-get download libgmp-dev libmpfr-dev libmpc-dev libmpc3 libmpfr6 libgmp10 flex bison m4
  for package in *.deb; do dpkg-deb -x "$package" ../host; done
)
V80_HOST_USR="$HOME/v80-soc/tools/host/usr" V80_JOBS=20 make v80_toolchain
```

The server produced GCC/G++ 13.2.0 and GNU binutils 2.42.0.20240723.
The upstream build emitted warnings including format, qualifier and
unused-result diagnostics. C and C++ link probes passed. No upstream
source patches were required. The host packages depend on the OS archive;
the source pins alone do not guarantee identical compiler executables.
