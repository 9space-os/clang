#!/bin/bash
# clang's sources are Rust's llvm-project with the port (toolchain/rust,
# branch plan9 of rust.git, its patches/llvm-project): no download here; this
# checks that they are there.
set -e
TOP=$(cd "$(dirname "$0")" && pwd)
. "$TOP/scripts/9space-paths.sh"
. "$TOP/scripts/lib.sh"	# fails without the Plan 9 driver in the sources
b=$(git --git-dir="$RUST_DIR/rust.git" rev-parse --abbrev-ref HEAD)
[ "$b" = plan9 ] || { echo "fetch.sh: $RUST_DIR/rust is on $b, not plan9" >&2; exit 1; }
echo "fetch.sh: sources $LLVM (rust.git plan9 $(git --git-dir="$RUST_DIR/rust.git" rev-parse --short HEAD))"
