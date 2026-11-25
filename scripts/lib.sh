# scripts/lib.sh: sourced by build.sh and the tests after TOP and the
# distribution's paths (scripts/9space-paths.sh).

# the sources: Rust's llvm-project, branch plan9 (toolchain/rust's fetch.sh)
LLVM=$RUST_DIR/rust/src/llvm-project
[ -f "$LLVM/clang/lib/Driver/ToolChains/Plan9.cpp" ] || {
	echo "clang: $LLVM has no Plan 9 driver: toolchain/rust's ./fetch.sh (branch plan9)" >&2
	exit 1
}

export objtype=${objtype:-amd64}
case $objtype in
amd64)	TRIPLE=x86_64-unknown-plan9 ;;
386)	TRIPLE=i686-unknown-plan9 ;;
arm64)	TRIPLE=aarch64-unknown-plan9 ;;
*)	echo "clang: objtype=$objtype: no target" >&2; exit 1 ;;
esac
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
