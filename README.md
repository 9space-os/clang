# 9front-clang

clang and lld for 9front amd64, 386, arm64 and riscv64 (targets
`x86_64-unknown-plan9`, `i686-unknown-plan9`, `aarch64-unknown-plan9`,
`riscv64-unknown-plan9`), cross on Linux and native on 9front, with LLVM's
own runtime: compiler-rt (builtins, crtbegin/crtend, emutls, `__wrap_main`),
libunwind, libc++abi and libc++ over APE. Programs
are static ELF with the same layout and ABI as 9space's gcc (`GCC_DIR`,
toolchain/gcc): the tree's `/$objtype/plan9.ld`, APE's headers and
libraries, System V calls; objects of both link together.

Log of the port: `NOTES.md`.

## Sources

There is no download of its own: the sources are Rust's llvm-project
(`$RUST_DIR/rust/src/llvm-project`, LLVM 23, branch `plan9` of
`$RUST_DIR/rust.git`), the same that Rust's LLVM for 9front is built from.
The port is in toolchain/rust's patch series `patches/llvm-project`
(`scripts/rust-patches.sh diff` there after a commit):

- `llvm/TargetParser`: the OS `plan9` (`Triple::Plan9`): ELF, emulated TLS.
- `clang/lib/Basic`: `Plan9TargetInfo` (`__plan9__`, `unix`; 386: `size_t`
  and `ptrdiff_t` are `long`, as with gcc; char signed on every machine).
- `clang/lib/Driver/ToolChains/Plan9.cpp`: include paths, `-D_POSIX_SOURCE
  -D_LIMITS_EXTENSION`, the link (`ld.lld -static -T /$objtype/plan9.ld
  --wrap=main`, crtbegin/crtend, `-lc++ -lc++abi`, compiler-rt, libunwind,
  `-lbsd -lap`).
- `-fplan9-extensions` (Sema): Plan 9 C's unnamed members by tag or typedef,
  the member named by its type (`p->Lock`), and a pointer to a struct
  converted to a pointer to such a member (`lock(p)`), at any offset and
  depth; two candidates at the same depth are an error.
- `#pragma varargck` (Parse, Sema `SemaPlan9`, llvm-project patch 0013): print
  formats checked as kencc checks them (9front's `sys/src/cmd/cc/dpchk.c`):
  `argpos`, `type` and `flag`, each call of an `argpos` function with a literal
  format, kencc's warnings (`format mismatch '%d' 'long', arg 2`, `more format
  than arguments`, `more arguments than format`) under `-Wplan9-format`, part of
  `-Wformat` and on by default (kencc's `-F`, which 9front's mkfiles pass);
  `-Wno-plan9-format` turns them off.
- kencc's other pragmas (`lib`, ...) are unknown pragmas, as with gcc:
  ignored, with a warning under `-Wunknown-pragmas`/`-Wall`; `#pragma lib`
  links nothing, name the libraries.
- `compiler-rt/lib/builtins/plan9_main.c`: `__wrap_main` (the floating point
  unit as on other systems, `.init_array`, `__plan9_mainstack` of APE's
  pthreads).

## Build

    ./fetch.sh                    # checks toolchain/rust's sources (its ./fetch.sh makes them)
    ./build.sh host               # clang, lld for Linux, all four targets -> build/host
    ./build.sh sysroot runtimes   # the tree as / and the runtimes -> build/$objtype/sysroot/$objtype/clang,
                                  # for 9front out/$objtype/$objtype/clang/{lib,include}
    ./build.sh native             # clang, lld, llvm-ar, -nm, -objcopy (-ranlib, -strip) for 9front -> out/$objtype/$objtype/clang/bin

`objtype=386`, `objtype=arm64` or `objtype=riscv64` before the last two for
those (default amd64). Needs the 9front tree built for that machine (`TREE`,
for riscv64 the riscv branch's `TREE_RISCV`; `CC=gcc ARCH=$objtype
build.exe`) and, for CMake's platform `Plan9`, toolchain/rust's
`cmake/Platform/Plan9.cmake`.

## Use (cross)

    S=build/amd64/sysroot
    build/host/bin/clang --target=x86_64-unknown-plan9 --sysroot=$S -O2 -o hello hello.c
    build/host/bin/clang --target=x86_64-unknown-plan9 --sysroot=$S -nostdinc \
        -I$S/amd64/include -I$S/sys/include -fplan9-extensions -c prog.c   # native Plan 9 C

## Use (on 9front)

    bind -b /$cputype/clang/bin /bin
    clang -O2 -o hello hello.c                    # for $objtype, as mk and 6c do
    objtype=arm64 clang++ -O2 -o hello hello.cc   # another machine's program

Each native clang has the backends of all four machines and picks the
target by `$objtype` (the triple of `--target` when given): the binaries are
in the machine's own `/$cputype/clang/bin`, the runtimes of each machine in
`/$objtype/clang/lib` and `/$objtype/clang/include`, next to its
`/$objtype/lib.gcc` and `/$objtype/include`, which the runtimes stage of
each objtype provides.

## Tests

    tests/cross.sh                # in the 9front guest: toolchain/gcc's test programs (APE, native
                                  # Plan 9 C, C99, pthreads, C++ with exceptions, threads, the library)
                                  # and tests/plan9ext.c (-fplan9-extensions), built by the cross clang
    tests/native.sh               # in the guest: the native clang builds the same tests, its objects
                                  # are the cross clang's; with objtype= for the other machines, whose
                                  # programs must be the cross clang's to the byte; tests/varargck.c:
                                  # #pragma varargck's warnings with the system's libc.h
    scripts/find-cxx-linkage.py   # what APE's headers declare with C++ linkage (none should)
