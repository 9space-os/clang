# scripts/lib.sh: sourced by build.sh and the tests after TOP and the
# distribution's paths (scripts/9space-paths.sh).

# the sources: Rust's llvm-project, branch plan9 (toolchain/rust's fetch.sh)
LLVM=$RUST_DIR/rust/src/llvm-project
[ -f "$LLVM/clang/lib/Driver/ToolChains/Plan9.cpp" ] || {
	echo "clang: $LLVM has no Plan 9 driver: toolchain/rust's ./fetch.sh (branch plan9)" >&2
	exit 1
}

# the machines, and the target of each (clang on 9front picks it by $objtype)
OBJTYPES="amd64 386 arm64 riscv64"
triple() {
	case $1 in
	amd64)	echo x86_64-unknown-plan9 ;;
	386)	echo i686-unknown-plan9 ;;
	arm64)	echo aarch64-unknown-plan9 ;;
	riscv64)	echo riscv64-unknown-plan9 ;;
	*)	echo "clang: objtype=$1: no target" >&2; return 1 ;;
	esac
}
export objtype=${objtype:-amd64}
TRIPLE=$(triple $objtype) || exit 1
# the 9front tree a machine's headers and libraries come from: riscv64 is
# built in the riscv branch's (TREE_RISCV), the others in TREE
tree_of() { case $1 in riscv64) echo "$TREE_RISCV" ;; *) echo "$TREE" ;; esac; }
# the backends of every clang, cross and native: all machines
LLVM_TARGETS="X86;AArch64;RISCV"
mkdir -p "$TOP/logs"

# conf DIR SRC ARGS...: cmake in DIR, again only when ARGS changed (DIR/.args)
conf() {
	local B=$1 S=$2; shift 2
	local a="$S $*"
	if [ ! -f "$B/build.ninja" ] || [ "$(cat "$B/.args" 2>/dev/null)" != "$a" ]; then
		rm -f "$B/CMakeCache.txt"
		(cd "$B" && cmake -G Ninja "$S" "$@")
		echo "$a" > "$B/.args"
	fi
}
