#!/bin/bash
# The native clang (out/$objtype, /$objtype/clang) in the 9front guest (the
# tree's sys/src/build/host/guest/boot-cli.sh): compile and run toolchain/gcc's
# tests/ape.c (APE, the driver's defaults), tests/plan9.c (native Plan 9 C) and
# tests/plan9ext.c (-fplan9-extensions), and with clang++ cxx.cc, eh.cc,
# cxxlib.cc (libc++, exceptions, threads over APE's pthreads); and compare the
# objects clang makes on 9front with the cross clang's (no debug info: the same
# code). The guest's root has no headers and archives: they come along.
# Prints "name ok" or "name FAIL ..." per test; log build/$objtype/native-test.log.
set -e
TOP=$(cd "$(dirname "$0")/.." && pwd)
. "$TOP/scripts/9space-paths.sh"
. "$TOP/scripts/lib.sh"
export PLAN9=$(cd "${PLAN9:-$TREE}" && pwd)
S=$TOP/build/$objtype/sysroot
G=$GCC_DIR/tests
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
E=$T/extra
mkdir -p "$E/$objtype" "$E/sys" "$E/tests"
cp -r "$TOP/out/$objtype/$objtype/clang" "$E/$objtype/"
cp -r "$PLAN9/$objtype/include" "$PLAN9/$objtype/lib.gcc" "$PLAN9/$objtype/plan9.ld" "$E/$objtype/"
cp -r "$PLAN9/sys/include" "$E/sys/"
cp "$G/ape.c" "$G/plan9.c" "$G/cxx.cc" "$G/eh.cc" "$G/cxxlib.cc" "$TOP/tests/plan9ext.c" "$E/tests/"
# the cross clang's objects, made as the native ones are (in /tests, by name:
# the same file symbol)
P9FLAGS="-O2 -fno-ident -nostdinc -I/$objtype/include -I/sys/include -fplan9-extensions -ffreestanding -fno-builtin"
(cd "$E/tests" &&
	"$TOP/build/host/bin/clang" --target=$TRIPLE --sysroot="$S" ${P9FLAGS//-I\//-I$S/} -c -o plan9.cross.o plan9.c &&
	"$TOP/build/host/bin/clang++" --target=$TRIPLE --sysroot="$S" -O2 -fno-ident -c -o eh.cross.o eh.cc)
cmds=(
	"bind -b /$objtype/clang/bin /bin"
	'cd /tests'
	"clang -O2 -o /tmp/ape ape.c && /tmp/ape; if(~ \$status '') echo ape ok; if not echo ape FAIL \$status"
	"clang $P9FLAGS -c plan9.c && clang -nostdlib -o /tmp/plan9 plan9.o -L/$objtype/lib.gcc -lc \`{clang --print-libgcc-file-name} && /tmp/plan9; if(~ \$status '') echo plan9 ok; if not echo plan9 FAIL \$status"
	"cmp plan9.o plan9.cross.o; if(~ \$status '') echo samecode ok; if not echo samecode FAIL \$status"
	"clang $P9FLAGS -c plan9ext.c && clang -nostdlib -o /tmp/plan9ext plan9ext.o -L/$objtype/lib.gcc -lc \`{clang --print-libgcc-file-name} && /tmp/plan9ext; if(~ \$status '') echo plan9ext ok; if not echo plan9ext FAIL \$status"
	"clang++ -O2 -o /tmp/cxx cxx.cc && /tmp/cxx; if(~ \$status '') echo cxx ok; if not echo cxx FAIL \$status"
	"clang++ -O2 -fno-ident -c eh.cc && clang++ -o /tmp/eh eh.o && /tmp/eh; if(~ \$status '') echo eh ok; if not echo eh FAIL \$status"
	"cmp eh.o eh.cross.o; if(~ \$status '') echo samecxx ok; if not echo samecxx FAIL \$status"
	"clang++ '-std=gnu++20' -O2 -o /tmp/cxxlib cxxlib.cc && /tmp/cxxlib; if(~ \$status '') echo cxxlib ok; if not echo cxxlib FAIL \$status"
)
tests="ape plan9 samecode plan9ext cxx eh samecxx cxxlib"
L=$TOP/build/$objtype/native-test.log
cd "$PLAN9"
MEM=${MEM:-2048} CMDWAIT=${CMDWAIT:-1200} UFS_EXTRA=$E bash sys/src/build/host/guest/boot-cli.sh "${cmds[@]}" > "$T/log" 2>&1 || true
tr -d '\r' < "$T/log" > "$L"
grep -E "^(${tests// /|}) (ok|FAIL)|^cxxlib: FAIL" "$L" || true
[ "$(grep -cE "^(${tests// /|}) ok" "$L")" = "$(echo $tests | wc -w)" ] ||
	{ echo "native: not all ok ($L)" >&2; exit 1; }
