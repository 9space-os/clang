#!/bin/bash
# Build the gcc port's test programs ($GCC_DIR/tests: APE and native Plan 9
# C, C99 math, stdio, time, wide characters, pthreads, C++ with exceptions,
# threads and the library) and clang's own (tests/*.c, *.cc here) with the
# cross clang (build/host, sysroot build/$objtype/sysroot) and run them in the
# 9front guest (the tree's sys/src/build/host/guest/boot-cli.sh; the programs
# in /tests). Prints one line per program: "name ok" or "name FAIL ...".
# Log: build/$objtype/cross-test.log. Needs ./build.sh host sysroot runtimes.
set -e
TOP=$(cd "$(dirname "$0")/.." && pwd)
. "$TOP/scripts/9space-paths.sh"
. "$TOP/scripts/lib.sh"
export PLAN9=$(cd "${PLAN9:-$(tree_of $objtype)}" && pwd)
S=$TOP/build/$objtype/sysroot
CC=("$TOP/build/host/bin/clang" --target=$TRIPLE --sysroot="$S")
CXX=("$TOP/build/host/bin/clang++" --target=$TRIPLE --sysroot="$S")
G=$GCC_DIR/tests
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/extra/tests"
O=$T/extra/tests
"${CC[@]}" -O2 -o "$O/ape" "$G/ape.c"
# native Plan 9 C: its headers and libc, compiler-rt's builtins for what the
# compiler calls (as gcc's -lgcc)
"${CC[@]}" -O2 -nostdinc -I"$S/$objtype/include" -I"$S/sys/include" -fplan9-extensions \
	-ffreestanding -fno-builtin -c -o "$T/plan9.o" "$G/plan9.c"
"${CC[@]}" -nostdlib -o "$O/plan9" "$T/plan9.o" -L"$S/$objtype/lib.gcc" -lc \
	"$("${CC[@]}" --print-libgcc-file-name)"
"${CC[@]}" -O2 -nostdinc -I"$S/$objtype/include" -I"$S/sys/include" -fplan9-extensions \
	-ffreestanding -fno-builtin -c -o "$T/plan9ext.o" "$TOP/tests/plan9ext.c"
"${CC[@]}" -nostdlib -o "$O/plan9ext" "$T/plan9ext.o" -L"$S/$objtype/lib.gcc" -lc \
	"$("${CC[@]}" --print-libgcc-file-name)"
"${CXX[@]}" -O2 -o "$O/cxx" "$G/cxx.cc"
"${CXX[@]}" -O2 -o "$O/eh" "$G/eh.cc"
"${CC[@]}" -O2 -frounding-math -o "$O/c99math" "$G/c99math.c"
for p in c99stdio c99time c99wchar pthread stdiothreads; do
	"${CC[@]}" -O2 -o "$O/$p" "$G/$p.c"
done
"${CXX[@]}" -std=gnu++20 -O2 -o "$O/cxxlib" "$G/cxxlib.cc"	# std::format: gcc 16 defaults to C++20, clang to C++17
"${CXX[@]}" -O2 -o "$O/cxxthreads" "$G/cxxthreads.cc"
tests="ape plan9 plan9ext cxx eh c99math c99stdio c99time c99wchar pthread stdiothreads cxxlib cxxthreads"
cmds=()
for p in $tests; do
	cmds+=("/tests/$p; if(~ \$status '') echo $p ok; if not echo $p FAIL \$status")
done
re="^(${tests// /|}) "
L=$TOP/build/$objtype/cross-test.log
cd "$PLAN9"
UFS_EXTRA=$T/extra bash "$PLAN9/sys/src/build/host/guest/boot-cli.sh" "${cmds[@]}" > "$T/log" 2>&1 || true
tr -d '\r' < "$T/log" > "$L"
grep -E "^(${tests// /|}): FAIL" "$L" || true
grep -E "$re(ok|FAIL)" "$L" || { tail -20 "$L"; exit 1; }
[ "$(grep -cE "${re}ok" "$L")" = "$(echo $tests | wc -w)" ]
