#!/bin/bash
# The native clang (out/$objtype, /$objtype/clang) in the 9front guest (the
# tree's sys/src/build/host/guest/boot-cli.sh): compile and run toolchain/gcc's
# tests/ape.c (APE, the driver's defaults), tests/plan9.c (native Plan 9 C) and
# tests/plan9ext.c (-fplan9-extensions), tests/varargck.c (#pragma varargck's
# warnings), and with clang++ cxx.cc, eh.cc,
# cxxlib.cc (libc++, exceptions, threads over APE's pthreads); and compare the
# objects clang makes on 9front with the cross clang's (no debug info: the same
# code). And for the other machines (objtype=386, arm64 on amd64, as mk does):
# their programs, C and C++, must be the cross clang's to the byte (those run
# in their guests, tests/cross.sh). The guest's root has no headers and
# archives: they come along.
# Prints "name ok" or "name FAIL ..." per test; log build/$objtype/native-test.log.
set -e
TOP=$(cd "$(dirname "$0")/.." && pwd)
. "$TOP/scripts/9space-paths.sh"
. "$TOP/scripts/lib.sh"
export PLAN9=$(cd "${PLAN9:-$(tree_of $objtype)}" && pwd)
S=$TOP/build/$objtype/sysroot
G=$GCC_DIR/tests
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
E=$T/extra
mkdir -p "$E/$objtype" "$E/sys" "$E/tests"
cp -r "$TOP/out/$objtype/$objtype/clang" "$E/$objtype/"
cp -r "$PLAN9/$objtype/include" "$PLAN9/$objtype/lib.gcc" "$PLAN9/$objtype/plan9.ld" "$E/$objtype/"
cp -r "$PLAN9/sys/include" "$E/sys/"
cp "$G/ape.c" "$G/plan9.c" "$G/cxx.cc" "$G/eh.cc" "$G/cxxlib.cc" "$TOP/tests/plan9ext.c" "$TOP/tests/varargck.c" "$E/tests/"
# the other machines: headers, plan9.ld, the archives the programs link, and
# clang's runtimes (build.sh runtimes for each)
others=
for o in $OBJTYPES; do
	[ $o != $objtype ] || continue
	R=$TOP/out/$o/$o/clang P=$(cd "$(tree_of $o)" && pwd)
	# a machine without runtimes is said, not left out silently
	[ -f "$R/lib/libc++.a" ] || { echo "$o SKIP: no runtimes (objtype=$o ./build.sh sysroot runtimes)"; continue; }
	mkdir -p "$E/$o/lib.gcc/ape" "$E/$o/clang"
	cp -r "$P/$o/include" "$P/$o/plan9.ld" "$E/$o/"
	cp "$P/$o/lib.gcc/libc.a" "$E/$o/lib.gcc/"
	cp "$P/$o/lib.gcc/ape/"lib{ap,bsd,pthread}.a "$E/$o/lib.gcc/ape/"
	cp -r "$R/lib" "$R/include" "$E/$o/clang/"
	others="$others $o"
done
# the cross clang's objects, made as the native ones are (in /tests, by name:
# the same file symbol)
p9flags() { echo "-O2 -fno-ident -nostdinc -I/$1/include -I/sys/include -fplan9-extensions -ffreestanding -fno-builtin"; }
P9FLAGS=$(p9flags $objtype)
(cd "$E/tests" &&
	"$TOP/build/host/bin/clang" --target=$TRIPLE --sysroot="$S" ${P9FLAGS//-I\//-I$S/} -c -o plan9.cross.o plan9.c &&
	"$TOP/build/host/bin/clang++" --target=$TRIPLE --sysroot="$S" -O2 -fno-ident -c -o eh.cross.o eh.cc)
# the other machines' programs: linked by the cross clang against a sysroot
# of the same files the guest gets (E itself)
for o in $others; do
	f=$(p9flags $o)
	(cd "$E/tests" &&
		"$TOP/build/host/bin/clang" --target=$(triple $o) --sysroot="$E" -O2 -fno-ident -o ape.$o.cross ape.c &&
		"$TOP/build/host/bin/clang" --target=$(triple $o) --sysroot="$E" ${f//-I\//-I$E/} -c -o plan9.$o.cross.o plan9.c &&
		"$TOP/build/host/bin/clang++" --target=$(triple $o) --sysroot="$E" -O2 -fno-ident -o eh.$o.cross eh.cc)
done
cmds=(
	"bind -b /$objtype/clang/bin /bin"
	'cd /tests'
	"clang -O2 -o /tmp/ape ape.c && /tmp/ape; if(~ \$status '') echo ape ok; if not echo ape FAIL \$status"
	"clang $P9FLAGS -c plan9.c && clang -nostdlib -o /tmp/plan9 plan9.o -L/$objtype/lib.gcc -lc \`{clang --print-libgcc-file-name} && /tmp/plan9; if(~ \$status '') echo plan9 ok; if not echo plan9 FAIL \$status"
	"cmp plan9.o plan9.cross.o; if(~ \$status '') echo samecode ok; if not echo samecode FAIL \$status"
	"clang $P9FLAGS -c plan9ext.c && clang -nostdlib -o /tmp/plan9ext plan9ext.o -L/$objtype/lib.gcc -lc \`{clang --print-libgcc-file-name} && /tmp/plan9ext; if(~ \$status '') echo plan9ext ok; if not echo plan9ext FAIL \$status"
	# #pragma varargck: varargck.c's one mismatch and nothing else
	"clang $P9FLAGS -fsyntax-only varargck.c >[2=1] | grep warning: > /tmp/vw; if(~ \`{wc -l < /tmp/vw} 1 && grep -s 'format mismatch .%d. .long., arg 2' /tmp/vw) echo varargck ok; if not { echo varargck FAIL; cat /tmp/vw }"
	"clang++ -O2 -o /tmp/cxx cxx.cc && /tmp/cxx; if(~ \$status '') echo cxx ok; if not echo cxx FAIL \$status"
	"clang++ -O2 -fno-ident -c eh.cc && clang++ -o /tmp/eh eh.o && /tmp/eh; if(~ \$status '') echo eh ok; if not echo eh FAIL \$status"
	"cmp eh.o eh.cross.o; if(~ \$status '') echo samecxx ok; if not echo samecxx FAIL \$status"
	"clang++ '-std=gnu++20' -O2 -o /tmp/cxxlib cxxlib.cc && /tmp/cxxlib; if(~ \$status '') echo cxxlib ok; if not echo cxxlib FAIL \$status"
)
tests="ape plan9 samecode plan9ext varargck cxx eh samecxx cxxlib"
# objtype=$o: compile and link, compare with the cross clang's
for o in $others; do
	cmds+=("objtype=$o clang -O2 -fno-ident -o ape.$o ape.c && cmp ape.$o ape.$o.cross; if(~ \$status '') echo ape.$o ok; if not echo ape.$o FAIL \$status"
		"objtype=$o clang $(p9flags $o) -c -o plan9.$o.o plan9.c && cmp plan9.$o.o plan9.$o.cross.o; if(~ \$status '') echo plan9.$o ok; if not echo plan9.$o FAIL \$status"
		"objtype=$o clang++ -O2 -fno-ident -o eh.$o eh.cc && cmp eh.$o eh.$o.cross; if(~ \$status '') echo eh.$o ok; if not echo eh.$o FAIL \$status")
	tests="$tests ape.$o plan9.$o eh.$o"
done
L=$TOP/build/$objtype/native-test.log
cd "$PLAN9"
MEM=${MEM:-2048} CMDWAIT=${CMDWAIT:-1200} UFS_EXTRA=$E bash sys/src/build/host/guest/boot-cli.sh "${cmds[@]}" > "$T/log" 2>&1 || true
tr -d '\r' < "$T/log" > "$L"
grep -E "^(${tests// /|}) (ok|FAIL)|^cxxlib: FAIL" "$L" || true
[ "$(grep -cE "^(${tests// /|}) ok" "$L")" = "$(echo $tests | wc -w)" ] ||
	{ echo "native: not all ok ($L)" >&2; exit 1; }
