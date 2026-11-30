#!/bin/bash
# clang for 9front: build stages, as toolchain/gcc's build.sh.
# Sources: Rust's llvm-project ($RUST_DIR/rust/src/llvm-project, branch plan9 of
# $RUST_DIR/rust.git; patches in $RUST_DIR/patches/llvm-project).
#
#   ./build.sh host       clang, lld for Linux (X86, AArch64, RISCV), one for all
#                         machines -> build/host; <triple>-clang & co. in
#                         build/host/bin
#   ./build.sh sysroot    the 9front tree as Plan 9's / for the cross clang
#                         -> build/$objtype/sysroot
#   ./build.sh runtimes   compiler-rt (builtins, crtbegin/end), libunwind,
#                         libc++abi, libc++ for 9front -> build/$objtype/sysroot/$objtype/clang,
#                         out/$objtype/$objtype/clang/{lib,include}
#   ./build.sh native     clang, lld that run on 9front -> out/$objtype/$objtype/clang/bin
#
# objtype=386, arm64 or riscv64 before any of them for those (default amd64;
# every arch from TREE, main's tree, which builds riscv64 too).
# Every native clang makes code for all of them (objtype= chooses, as with mk):
# a 9front machine has the runtimes of each objtype in /$objtype/clang/lib,
# the binaries only in its own /$cputype/clang/bin.
# Logs: logs/<stage>[.$objtype].log.
set -e
TOP=$(cd "$(dirname "$0")" && pwd)
. "$TOP/scripts/9space-paths.sh"
. "$TOP/scripts/lib.sh"

stage_host() {
	local B=$TOP/build/host
	mkdir -p "$B"
	conf "$B" "$LLVM/llvm" \
		-DCMAKE_BUILD_TYPE=Release \
		-DLLVM_ENABLE_PROJECTS="clang;lld" \
		-DLLVM_TARGETS_TO_BUILD="$LLVM_TARGETS" \
		-DLLVM_ENABLE_ASSERTIONS=ON \
		-DLLVM_APPEND_VC_REV=OFF \
		-DLLVM_CCACHE_BUILD=ON \
		-DLLVM_PARALLEL_LINK_JOBS=2 \
		-DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
		-DLLVM_BUILD_UTILS=ON -DLLVM_INSTALL_UTILS=ON \
		-DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF \
		-DCLANG_ENABLE_OBJC_REWRITER=OFF -DCLANG_ENABLE_STATIC_ANALYZER=OFF
	(cd "$B" && ninja -j${JOBS:-10} clang lld llvm-ar llvm-ranlib llvm-nm llvm-objdump \
		llvm-readelf llvm-strip llvm-objcopy llvm-config FileCheck count not)
	local t
	for t in $(for o in $OBJTYPES; do triple $o; done); do
		ln -sf clang "$B/bin/$t-clang"
		ln -sf clang "$B/bin/$t-clang++"
	done
}

# the 9front tree as Plan 9's / (as toolchain/gcc's sysroot.sh): its headers,
# libraries (APE's in lib.gcc/ape) and plan9.ld; clang's own tree
# $objtype/clang a directory of its own (the runtimes go in).  Needs the tree
# built for $objtype (CC=gcc ARCH=$objtype build.exe).
stage_sysroot() {
	local P=$(cd "$(tree_of $objtype)" && pwd) S=$TOP/build/$objtype/sysroot f
	for f in $objtype/include sys/include $objtype/lib.gcc/ape/libap.a $objtype/lib.gcc/libc.a $objtype/plan9.ld; do
		[ -e "$P/$f" ] || { echo "sysroot: no $P/$f (build the tree first)" >&2; return 1; }
	done
	"$GCC_DIR/scripts/tree-current.sh" "$P" $objtype
	mkdir -p "$S/$objtype/clang" "$S/sys"
	for f in $objtype/include $objtype/lib.gcc $objtype/plan9.ld sys/include; do
		ln -sfn "$P/$f" "$S/$f"
	done
}

# cmake for 9front: the cross clang, the sysroot
export CLANG9HOST=$TOP/build/host CLANG9SYSROOT=$TOP/build/$objtype/sysroot CLANG9TRIPLE=$TRIPLE RUST_DIR
CROSS=(-DCMAKE_TOOLCHAIN_FILE="$TOP/cmake/plan9-clang.cmake" -DCMAKE_BUILD_TYPE=Release
	-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY)

# compiler-rt's builtins (with plan9_main.c's __wrap_main, emutls, crtbegin.o,
# crtend.o), then libunwind, libc++abi, libc++ over APE; installed into the
# sysroot's $objtype/clang, the tree /$objtype/clang has them in the same places
stage_runtimes() {
	local C=$CLANG9SYSROOT/$objtype/clang V
	# the tree's APE archive from its headers as they are (gcc's check)
	"$GCC_DIR/scripts/tree-current.sh" "$(cd "$(tree_of $objtype)" && pwd)" $objtype
	V=$("$CLANG9HOST/bin/clang" -dumpversion); V=${V%%.*}
	local B=$TOP/build/$objtype/builtins
	mkdir -p "$B"
	# LLVM's cmake files: the host build's (not a system LLVM's)
	conf "$B" "$LLVM/compiler-rt" "${CROSS[@]}" \
		-DLLVM_CMAKE_DIR="$CLANG9HOST/lib/cmake/llvm" \
		-DCMAKE_INSTALL_PREFIX="$C" \
		-DCOMPILER_RT_INSTALL_PATH="$C/lib/clang/$V" \
		-DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=OFF \
		-DCOMPILER_RT_OS_DIR=plan9 \
		-DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON \
		-DCOMPILER_RT_BUILD_BUILTINS=ON -DCOMPILER_RT_BUILD_CRT=ON \
		-DCOMPILER_RT_BUILD_SANITIZERS=OFF -DCOMPILER_RT_BUILD_XRAY=OFF \
		-DCOMPILER_RT_BUILD_LIBFUZZER=OFF -DCOMPILER_RT_BUILD_PROFILE=OFF \
		-DCOMPILER_RT_BUILD_MEMPROF=OFF -DCOMPILER_RT_BUILD_ORC=OFF \
		-DCOMPILER_RT_BUILD_CTX_PROFILE=OFF -DCOMPILER_RT_BUILD_GWP_ASAN=OFF \
		-DCOMPILER_RT_INCLUDE_TESTS=OFF \
		-DCOMPILER_RT_EXCLUDE_ATOMIC_BUILTIN=OFF
	(cd "$B" && ninja install)
	B=$TOP/build/$objtype/runtimes
	mkdir -p "$B"
	conf "$B" "$LLVM/runtimes" "${CROSS[@]}" \
		-DCMAKE_INSTALL_PREFIX="$C" \
		-DLLVM_ENABLE_RUNTIMES="libunwind;libcxxabi;libcxx" \
		-DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=OFF \
		-DLLVM_INCLUDE_TESTS=OFF \
		-DLIBUNWIND_IS_BAREMETAL=ON -DLIBUNWIND_ENABLE_SHARED=OFF \
		-DLIBUNWIND_ENABLE_THREADS=ON -DLIBUNWIND_USE_COMPILER_RT=ON \
		-DLIBCXXABI_ENABLE_SHARED=OFF -DLIBCXXABI_USE_LLVM_UNWINDER=ON \
		-DLIBCXXABI_USE_COMPILER_RT=ON -DLIBCXXABI_ENABLE_STATIC_UNWINDER=ON \
		-DLIBCXXABI_HAS_PTHREAD_API=ON \
		-DLIBCXXABI_HAS_CXA_THREAD_ATEXIT_IMPL=OFF \
		-DLIBCXX_ENABLE_SHARED=OFF -DLIBCXX_USE_COMPILER_RT=ON \
		-DLIBCXX_CXX_ABI=libcxxabi -DLIBCXX_ENABLE_STATIC_ABI_LIBRARY=OFF \
		-DLIBCXX_HAS_PTHREAD_API=ON -DLIBCXX_INCLUDE_BENCHMARKS=OFF \
		-DLIBCXX_ENABLE_FILESYSTEM=ON
	(cd "$B" && ninja install)
	# for 9front, /$objtype/clang: the native stage adds bin and the headers
	# of lib/clang/N (the running clang's resource directory)
	local O=$TOP/out/$objtype/$objtype/clang
	rm -rf "$O/include" "$O/lib/clang/$V/lib" "$O"/lib/*.a "$O"/lib/*.json
	mkdir -p "$O/lib"
	cp -r "$C/include" "$O/"
	cp -r "$C/lib/." "$O/lib/"
}

# clang and lld that run on 9front, built by the cross clang against the
# runtimes (libc++ over APE), static; the tablegens are the host build's;
# zlib is APE's (the tree's objects have zlib-compressed debug sections).
# With LLVM's binutils, the build tool's for TOOLSET=clang (sys/src/cmd/build:
# llvm-ar, llvm-nm, llvm-objcopy; llvm-ranlib and llvm-strip copies of the
# first and last, they take their mode from their name).
# Installed as the tree /$objtype/clang/bin and lib/clang/N/include
# (out/$objtype/$objtype/clang; the runtimes stage puts in lib, include).
# The backends of all three machines: objtype= picks the target, as with mk.
# Plan 9 has no symbolic links: clang++, clang-cpp and ld.lld are rc scripts.
stage_native() {
	local B=$TOP/build/$objtype/native O=$TOP/out/$objtype V
	"$GCC_DIR/scripts/tree-current.sh" "$(cd "$(tree_of $objtype)" && pwd)" $objtype
	V=$("$CLANG9HOST/bin/clang" -dumpversion); V=${V%%.*}
	mkdir -p "$B"
	conf "$B" "$LLVM/llvm" "${CROSS[@]}" \
		-DLLVM_ENABLE_PROJECTS="clang;lld" \
		-DLLVM_TARGETS_TO_BUILD="$LLVM_TARGETS" \
		-DLLVM_HOST_TRIPLE=$TRIPLE -DLLVM_DEFAULT_TARGET_TRIPLE=$TRIPLE \
		-DLLVM_NATIVE_TOOL_DIR="$CLANG9HOST/bin" \
		-DCMAKE_INSTALL_PREFIX=/$objtype/clang \
		-DCLANG_RESOURCE_DIR=/$objtype/clang/lib/clang/$V \
		-DLLVM_ENABLE_LIBCXX=ON \
		-DLLVM_ENABLE_THREADS=ON \
		-DLLVM_ENABLE_ZLIB=FORCE_ON \
		-DZLIB_LIBRARY="$CLANG9SYSROOT/$objtype/lib.gcc/ape/libz.a" \
		-DZLIB_INCLUDE_DIR="$CLANG9SYSROOT/sys/include/ape" \
		-DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF \
		-DLLVM_ENABLE_LIBEDIT=OFF -DLLVM_ENABLE_LIBPFM=OFF -DLLVM_ENABLE_BINDINGS=OFF \
		-DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_FFI=OFF \
		-DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF \
		-DLLVM_INCLUDE_DOCS=OFF -DLLVM_INCLUDE_UTILS=OFF -DLLVM_BUILD_UTILS=OFF \
		-DLLVM_ENABLE_PIC=OFF -DLLVM_ENABLE_ASSERTIONS=OFF -DLLVM_ENABLE_PLUGINS=OFF \
		-DLLVM_APPEND_VC_REV=OFF \
		-DLLVM_ENABLE_BACKTRACES=OFF -DLLVM_ENABLE_CRASH_OVERRIDES=OFF \
		-DLLVM_ENABLE_ONDISK_CAS=OFF -DCMAKE_DISABLE_FIND_PACKAGE_Backtrace=ON \
		-DCLANG_ENABLE_STATIC_ANALYZER=OFF -DCLANG_ENABLE_OBJC_REWRITER=OFF \
		-DCLANG_PLUGIN_SUPPORT=OFF -DCLANG_BUILD_TOOLS=OFF -DLLVM_BUILD_TOOLS=OFF \
		-DCMAKE_THREAD_LIBS_INIT= -DCMAKE_HAVE_THREADS_LIBRARY=1 -DCMAKE_USE_PTHREADS_INIT=1 \
		-DThreads_FOUND=TRUE -DCMAKE_HAVE_LIBC_PTHREAD=1
	(cd "$B" && ninja -j${JOBS:-10} clang lld llvm-ar llvm-nm llvm-objcopy)
	rm -rf "$O/$objtype/clang/bin" "$O/$objtype/clang/lib/clang/$V/include"
	mkdir -p "$O/$objtype/clang/bin"
	cp "$B/bin/clang-$V" "$O/$objtype/clang/bin/clang"
	cp "$B/bin/lld" "$O/$objtype/clang/bin/lld"
	local t
	for t in llvm-ar llvm-nm llvm-objcopy; do cp "$B/bin/$t" "$O/$objtype/clang/bin/$t"; done
	cp "$B/bin/llvm-ar" "$O/$objtype/clang/bin/llvm-ranlib"
	cp "$B/bin/llvm-objcopy" "$O/$objtype/clang/bin/llvm-strip"
	(cd "$O/$objtype/clang/bin" && "$CLANG9HOST/bin/llvm-strip" clang lld llvm-ar llvm-nm llvm-objcopy llvm-ranlib llvm-strip)
	local w
	# (rc: an argument with = in it is quoted)
	for w in "clang++:clang '--driver-mode=g++'" "clang-cpp:clang '--driver-mode=cpp'" "ld.lld:lld -flavor gnu"; do
		printf '#!/bin/rc\n# clang'"'"'s tree has no links: %s is %s\nexec /%s/clang/bin/%s $*\n' \
			"${w%%:*}" "${w#*:}" "$objtype" "${w#*:}" > "$O/$objtype/clang/bin/${w%%:*}"
		chmod +x "$O/$objtype/clang/bin/${w%%:*}"
	done
	# the resource directory (clang's headers: those of every machine)
	mkdir -p "$O/$objtype/clang/lib/clang/$V"
	cp -r "$CLANG9HOST/lib/clang/$V/include" "$O/$objtype/clang/lib/clang/$V/"
}

case $# in 0) echo "usage: [objtype=386|arm64] ./build.sh host|sysroot|runtimes|native..." >&2; exit 1 ;; esac
for s; do
	case $s in
	host|sysroot|runtimes|native) ;;
	*) echo "build.sh: no stage $s" >&2; exit 1 ;;
	esac
	log=$TOP/logs/$s$( [ $s = host ] || echo ".$objtype" ).log
	echo "build.sh: $s ($objtype) -> $log"
	# in a job of its own: set -e holds in it (in "stage || ..." bash ignores it)
	stage_$s > "$log" 2>&1 &
	wait $! || { echo "build.sh: $s failed, see $log" >&2; exit 1; }
done
