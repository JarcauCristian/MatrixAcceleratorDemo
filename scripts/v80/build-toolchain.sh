#!/usr/bin/env bash
# Build the bare-metal compiler from the three gitlinks used by the newlib target.
set -euo pipefail
export LC_ALL=C
work=$PWD/runs/v80/gnu
src=$work/source
revision=44c779a14a0b4592a1860648adb3eda46de1d109
if [[ $V80_RISCV != "$work/install" ]]; then
    echo "Unset V80_RISCV to build in $work/install; external toolchains are read-only." >&2
    exit 1
fi
if [[ -e $work ]]; then
    echo "Move $work aside before a fresh build." >&2
    exit 1
fi
mkdir -p "$work/build"

fetch() {
    local path=$1 url=$2 sha=$3
    git init -q "$path"
    git -C "$path" fetch -q --depth=1 --no-tags "$url" "$sha"
    git -C "$path" checkout -q --detach "$sha"
    [[ $(git -C "$path" rev-parse HEAD) == "$sha" ]]
    echo "$sha $url"
}
fetch "$src" https://github.com/alex2kameboss/MA-riscv-gnu-toolchain.git "$revision"
for component in binutils gcc newlib; do
    url=$(git -C "$src" config -f .gitmodules --get "submodule.$component.url")
    sha=$(git -C "$src" rev-parse "HEAD:$component")
    fetch "$src/$component" "$url" "$sha"
done

cd "$work/build"
export CFLAGS='-O1 -g0 -std=gnu17'
export CXXFLAGS='-O1 -g0'
# Optional user-space Ubuntu packages on x86-64 hosts without development headers.
if [[ -n ${V80_HOST_USR:-} ]]; then
    export PATH="$V80_HOST_USR/bin:$PATH"
    export BISON_PKGDATADIR="$V80_HOST_USR/share/bison"
    export CPPFLAGS="-I$V80_HOST_USR/include -I$V80_HOST_USR/include/x86_64-linux-gnu"
    export LDFLAGS="-L$V80_HOST_USR/lib/x86_64-linux-gnu"
fi
"$src/configure" --prefix="$V80_RISCV" --disable-linux --disable-gdb \
    --with-arch=rv64im_zicsr --with-abi=lp64 --with-cmodel=medany
if grep -q 'test "true" = "true".*download_prerequisites' Makefile; then
    echo "Install the GMP, MPFR and MPC development libraries first." >&2
    exit 1
fi
make -j"${V80_JOBS:-4}" MAKEINFO=true BINUTILS_TARGET_FLAGS_EXTRA=--without-expat newlib
"$V80_RISCV/bin/riscv64-unknown-elf-gcc" --version
