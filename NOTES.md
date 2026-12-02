# 9front-clang — Log

## Part 1: the target (2026-11-25)

Goal: clang and lld for 9front (amd64, 386, arm64), cross and native, with
LLVM's own runtime (compiler-rt, libunwind, libc++abi, libc++ over APE), able
to build APE programs, C++ and Plan 9 C (`-fplan9-extensions`), later the
tree itself. The model is 9space's gcc (toolchain/gcc): its predefined
macros, include order, link layout and `__wrap_main` are what clang
matches; written from their behaviour, not from gcc's sources.

Sources: Rust's llvm-project (LLVM 23.1.5, Rust's archive carries clang, lld,
compiler-rt and the C++ runtimes), branch `plan9` of toolchain/rust's
rust.git: one series with the APE patch Rust's LLVM needed already.

- **Triple**: `plan9` is an OS of its own now (`Triple::Plan9`; before it
  parsed as an unknown OS). ELF; emulated TLS by default (9front sets no
  `%fs`; gcc: emutls). rustc is unaffected: it sets the TLS model itself,
  and the 386 stack alignment stays 4 (X86Subtarget gives 16 only to Linux,
  Darwin, kFreeBSD and 64 bit), as 9front starts 386 programs.
- **Types** (gcc's `-dM -E`, `build/ref/gcc-*.h`): 386 `size_t`,
  `ptrdiff_t`, `intptr_t` are `long`; `wint_t` unsigned; `wchar_t` int on x86,
  unsigned on arm64; char signed on arm64 too (`DEFAULT_SIGNED_CHAR`).
- **Driver**: APE's headers first, clang's after (as gcc: APE's stddef.h,
  stdarg.h are the ones), extern "C" in C++; `-D_POSIX_SOURCE=
  -D_LIMITS_EXTENSION=` unless `-nostdinc`; no PIC/PIE; the link as gcc's
  (`-static -z noseparate-code -z max-page-size=0x1000 -z noexecstack -T
  /$objtype/plan9.ld --wrap=main`), the libraries of clang's tree
  (`/$objtype/clang/lib`) before APE's (`lib.gcc/ape`) and the native ones
  (`lib.gcc`). compiler-rt is looked up in clang's tree, not in the running
  clang's resource directory: a cross and a native clang use the same files.
- **-fplan9-extensions**: LLVM 23 has `-fms-anonymous-structs` apart from
  `-fms-extensions`; Plan 9's option implies it and adds the member by its
  type's name (a lookup after the normal one fails: no new names, so no new
  collisions) and the pointer conversion (in the assignment constraints:
  assignment, argument, return), both breadth first through unnamed members.
- **Pragmas**: kencc's (`varargck`, 567 in the tree; `incomplete`, `lib`,
  `src`, `profile`, `ref`) stay unknown pragmas: ignored without a word by
  default, warned about with `-Wunknown-pragmas` (in `-Wall`), as with gcc.
  Silencing them would hide what is lost (format checks, a library not
  linked); `varargck` is to become real format checking with Plan 9's verbs.
- **Runtime**: `plan9_main.c` (`__wrap_main`); libunwind as on bare metal
  (`LIBUNWIND_IS_BAREMETAL`: the program's `.eh_frame` between the linker
  script's `__eh_frame_start` and `__eh_frame_end`, no `dl_iterate_phdr`);
  libc++'s locale layer `__locale_dir/support/plan9.h` (only C's locale,
  UTF-8).

## Part 2: cross on Linux, the runtimes (2026-11-25)

- `build.sh host` (clang, lld, LLVM tools; X86, AArch64; assertions on; 3442
  steps): Rust's archive lacks `third-party/unittest`, so no LLVM tests
  (`LLVM_INCLUDE_TESTS=OFF`); clang's lit tests are run by hand with
  `clang -cc1 -verify` (`clang/test/Sema/plan9-extensions.c`).
- `-dM -E` against gcc's (`build/ref/`): the types match; `__INT_FAST16/32_TYPE__`
  differ as between gcc and clang on Linux, APE's `<stdint.h>` defines those
  types itself. 386: clang's default CPU for an unknown OS was pentium4
  (SSE2); `pentium` now, as gcc's `--with-arch=pentium`.
- `-fplan9-extensions`: `MemberExpr` asserts that its name is the member's:
  a member found by its type's name keeps the field's empty name; deeper
  ones go through an `IndirectFieldDecl` (chain of 2 at least). Two unnamed
  members with a member of the same name are an error (as gcc; the error at
  the member, as clang's anonymous structs have it): only members without
  members can be ambiguous. C23's omitted parameter names are not
  diagnosed under it (Plan 9 C's own).
- compiler-rt: its cmake found the host's system LLVM (`/usr/lib64/cmake/llvm`,
  zstd as a shared library): `LLVM_CMAKE_DIR` is the host build's.
  crtbegin/crtend need the OS in `builtin-config-ix.cmake`'s list. build.sh
  ran a stage as `stage || fail`, where bash ignores `set -e`: a stage is a
  job of its own now (`stage & wait`).
- `-fno-use-cxa-atexit` by default (APE has no `__cxa_atexit`; gcc's
  `DEFAULT_USE_CXA_ATEXIT 0`). libc++abi's probe for
  `__cxa_thread_atexit_impl` cannot link (static try_compile) and said yes:
  off (`LIBCXXABI_HAS_CXA_THREAD_ATEXIT_IMPL=OFF`), libc++abi's own fallback.
- libc++ over APE: its own ctype tables (`_LIBCPP_PROVIDES_DEFAULT_RUNE_TABLE`,
  as for musl and OpenBSD); no catopen; `std::filesystem` as on z/OS (whole
  seconds, `remove_all` by the directory iterator: no `unlinkat`, `fdopendir`).
- APE, fixed at the cause in the tree (main 9bd0e8eb2 and after): `ctype.h`'s
  macros for C only (C++ wants functions); `strerror_r` declared (its buffer
  `char *`, it was `const char *`); `struct lconv` with C99's `int_*`
  members; the C99/POSIX additions of `math.h`, `fenv.h`, `inttypes.h`,
  `sys/time.h` in `extern "C"` (gcc made every APE header implicitly
  extern "C", `SYSTEM_IMPLICIT_EXTERN_C`; clang does not):
  `scripts/find-cxx-linkage.py` lists what a header declares with C++
  linkage. `plan9.ld`: `__eh_frame_start/_end` and `.eh_frame_hdr`
  (`__eh_frame_hdr_start/_end`, empty without `--eh-frame-hdr`) for libunwind.
- `std::format` needs C++20: g++ 16 defaults to gnu++20, clang 23 to
  gnu++17; tests say `-std=gnu++20` (`-std=c++20` sets `__STRICT_ANSI__`,
  and APE's `<math.h>` then has no `M_PI`).

## Part 3: native (2026-11-26)

`build.sh native`: clang and lld for 9front, built by the cross clang
against libc++ (LLVM_ENABLE_LIBCXX), static, tablegens from build/host,
`CLANG_RESOURCE_DIR` absolute (`/$objtype/clang/lib/clang/N`: the binary is
run as /bin/clang); 88 MB and 57 MB stripped. Plan 9 has no symbolic links:
`clang++`, `clang-cpp`, `ld.lld` are rc scripts (an argument with `=` quoted:
rc takes `=` for an assignment). tests/native.sh 8/8 in the guest; the
objects equal the cross clang's (`-fno-ident`: `.comment` names the commit
the build was configured at).

What it took:
- libc++abi's `__cxa_thread_atexit` (thread_local destructors) only for Linux
  and Fuchsia: Plan 9 too (patch 0006).
- `getMainExecutable`: realpath(argv[0]) failed for a bare `clang` (rc gives
  argv[0] as typed): clang re-execs itself (the crash report's `clang -E`)
  and looks for ld.lld beside itself; now looked up in rc's `$path`, which
  APE gives as `path` with `\001` between the elements (patch 0005).
- lld: the tree's objects have zlib-compressed debug sections: zlib is APE's
  (`LLVM_ENABLE_ZLIB=FORCE_ON`, `lib.gcc/ape/libz.a`).
- C++ failed natively only: libc++'s headers were skipped. APE's `ino_t` and
  `dev_t` were 16 bits and `dirtostat.c` cut `qid.path` to them; clang knows a
  file by (st_dev, st_ino) and took unread headers for read ones. Fixed in APE
  (the user's decision): `ino_t` 64 bits, `dev_t` 32 (`(type<<16)|dev`), pcc(1);
  the tree, gcc's libstdc++ (cross and native) and clang's runtimes built again.

## Part 4: every machine's programs, objtype= (2026-11-26)

clang on 9front makes the programs of `$objtype`, as mk, 6c and 8c do
(patch 0007: `sys::getDefaultTargetTriple` follows `$objtype`; `--target`
still wins). Each native clang has the backends of all machines
(`LLVM_TARGETS` in scripts/lib.sh: X86, AArch64, RISCV; 108 MB). A machine
needs the runtimes of every objtype it builds for in `/$objtype/clang/lib`
and `include`, beside `/$objtype/lib.gcc`: the runtimes stage now installs
them into `out/$objtype/$objtype/clang/{lib,include}`, the native stage only
`bin` and the resource headers (`lib/clang/N/include`).

tests/native.sh: in the amd64 guest `objtype=386` and `objtype=arm64` build
ape.c, plan9.c and eh.cc; the programs equal the cross clang's to the byte
(those run in their own guests, tests/cross.sh); 14/14.

riscv64: see part 7.

The sysroot, runtimes and native stages first run toolchain/gcc's
`scripts/tree-current.sh`: no APE header newer than the tree's libap.a (the
native ld that was bfd compiled against old headers and linked against the
wide struct stat's libap.a, 2026-11-26).

tests/cross.sh for 386 and arm64 in their guests: 13/13 each. arm64 first
failed to link c99math (no `truncl`): APE's arm64 libap had no `ceill`,
`truncl`, `expm1l` (amd64 and 386 get them from musl's x86 assembly,
floorl.s and expl.s, that arm64.list's C files did not replace); the tree's
gcc 4528c462c adds musl 1.2.5's C files, merged into main, nix, riscv.

LLVM_APPEND_VC_REV=OFF (host and native): the version strings name no
commit. lld writes its version into every program's .comment, and the git
commit of toolchain/rust (where LLVM looks for one) changed between the host
and the native builds: native.sh's objtype= programs differed from the cross
clang's in .comment only (386, arm64 guests).

## Part 5: the tree with clang (2026-11-26)

The whole amd64 tree builds with clang (853 files, a worktree of main,
`tree-clang`): libc, the libraries, programs, kernels, the LinuxKPI and its
drivers, APE's libraries (Mesa in C and C++, Wayland, SDL3, ...), and the
Rust programs. No object has a GCC .comment, there is no libgcc.a: the
runtime is compiler-rt (`/$objtype/lib.gcc/$CCRT`, libclang_rt.builtins.a),
C++'s libc++ and libunwind (wsys: `std::__1`, `__udivti3`, clang's
`__wrap_main`).

    PATH=$CLANG_DIR/build/host/bin:$PATH CC=x86_64-unknown-plan9-clang ARCH=amd64 sys/src/cmd/build/build.exe -D

The target is the compiler's: on Linux by its name (`<triple>-clang`, as
build/host/bin has them), on 9front `$objtype` (patch 0007); the manifests
have no `--target`, so also those without cflags.json (the LinuxKPI's) get
it. prep-objtype.sh refuses a CC that does not make Plan 9 code.

What the tree needed (main and gcc, merged):
- gcc-only flags in files per compiler, `$TOOLSET.json` (build.exe sets
  TOOLSET from CC: gcc, clang): `/$ARCH/kernel.$TOOLSET.json` (386's stack
  alignment: gcc's incoming/preferred=2, clang's -mstack-alignment=4; clang
  `--no-rosegment`), `sys/src/9/$TOOLSET.json` (the volatile check under
  either name), `/386/$TOOLSET.json`, musl's, Mesa's (vendor.py: meson's
  gcc-only flags and defines, `sys/src/mesa/cc/gcconly-<digest>`).
- kernels and klibs `-ffreestanding` (Plan 9's `void main`); kernel.ld's
  .bss without its own AT (lld made a third PT_LOAD); libsec amd64's
  displacements of 2^31 and more written signed; octal escapes where `\x`
  ran into the next character (file.c, torrent.c, xen/dpart.c).
- build.exe: a C++ source without its `-std=c11`.
- ape.sh, wayland/build.sh, cargo.sh by CC's toolset (mesa/common.sh's XCC
  & co.: toolchain/clang's cross clang with a sysroot view of the tree and
  `/$objtype/clang`).
- Rust: its Plan 9 target leaves the runtime to the C driver and links with
  the C++ driver (toolchain/rust); clang's driver links libunwind always
  (patch 0008).

## Part 6: 386 and arm64 with clang, every machine boots (2026-11-27)

The tree builds with clang for every machine (386 842, arm64 840 files) and
the systems boot: amd64 19/19, 386 19/19, arm64 12/12; amd64 gpu 203/203.

What it took besides part 5:
- the kernelgen steps (initcode, rebootcode, apbootstrap, the bootfs' boot)
  compiled with the host's gcc whatever CC was; now with CC's compiler
  (the tree's sys/src/build/lib/target.sh: clang, ld.lld --image-base=0,
  llvm-objcopy). Their outputs of clang equal gcc's.
- `-fplan9-extensions`: a member `struct Tag;` names the visible Tag also in
  a record at block scope (386/vlrt.c; llvm-project 0009).
- arm64 getfcr.S `.arch_extension fp` (LLVM's assembler refuses fpcr/fpsr
  under the kernel's -mgeneral-regs-only).
- An LLVM bug (llvm-project 0011, found by the build-9space-on-itself
  session with gdb): AArch64 selected a read of a reserved register (a
  global register variable, -ffixed-x26: the kernel's `up`) as a pseudo
  that named the register only as an immediate; the schedulers then moved
  a later write above the read. schedinit set up = nil before up->mach =
  nil, a store to 0, and the fault, with up nil, ran down the Mach stack
  ("kenter: 0 stack bytes left"). Now a CopyFromReg; llc test
  CodeGen/AArch64/read-register-reserved-order.ll.
- `-no-pie` accepted silently (rustc passes it; llvm-project 0010).

`-D` does not see a new compiler: after a compiler fix, remove the objects.

## Part 7: riscv64, the guest tests on every machine (2026-11-27)

The riscv branch merged main (it was 941 commits behind: no APE locale for
libc++). clang's riscv64 parts are in the series (llvm-project 0012:
Plan9TargetInfo for RISCV64; as the tree's riscv64/cflags.json and 9space's
gcc: code model medany, char signed, no linker relaxation, since nothing
sets gp and jc's code uses it as its static base; Driver/plan9.c tests the
defines and the link line). The runtimes build; tests/cross.sh 13/13 in the
riscv64 guest. The tree builds with clang (838 files, as gcc), boots 12/12,
guest 326/326. The native clang (build.sh native, out/riscv64) in the
riscv64 guest: tests/native.sh 17/17 (C, C++, exceptions, libc++; the same
code as the cross clang's; with objtype= the programs of amd64, 386 and
arm64 equal the cross clang's to the byte).

What riscv64 needed in the tree (riscv branch):
- the toolset scheme of the other machines (`/$ARCH/$TOOLSET.json`,
  `$CCRT`, riscv64/clang.json); the kernel's up and m as `-ffixed-x26
  -ffixed-x27` (clang knows no `-ffixed-s10`; gcc takes both, same code);
- plan9.ld's `__eh_frame_*` and `.eh_frame_hdr` for libunwind; APE
  float.h with the compiler's limits (long double is a 128-bit quad: `%Lf`,
  `strtold`); musl's ceill, truncl, expm1l, as on arm64;
- for gcc and clang alike, red since main's tests came in: the segment
  device in the riscv64 kernels, notify's handler per process (the kernel
  passes a0/a1, libc's notify the plain system call), and the syscall
  stubs' 8-byte lengths for segattach, segfree, segflush (usize).

The initcode had to be placed exactly: ld.lld rounds `-Ttext` up to the
section's alignment (amd64's 0x200028 became 0x200030, every string of the
initcode 8 bytes off: "boot process died: 'ot'"); gen-initcode-i.sh now
puts init9's code in a section of its own by a linker script (gcc's
initcode unchanged byte for byte).

A bug of the source that clang showed (riscv64 first, every machine
affected): namec's `c` changes after waserror() (walk, domount take &c) and
its handler closes it. clang inferred from walk/domount/findmount that &c
is not captured and kept c in a register; after error()'s gotolabel it was
up->dot or up->slash again, closed a second time, freed while in use
(reservetest: walk's c->path nil). Found by linking gcc's kernel objects
with one of clang's (chan.o), `#pragma clang optimize off` per function
(findmount), then findmount weak (optimized, but no inference in its
callers: fine). Fix in the tree: `Chan *volatile c`, walk/domount/findmount
take a `Chan *volatile*`.

The guest tests with clang on every machine: amd64 331/331, arm64 325/325,
riscv64 326/326; 386 167 passed, four tests failed, the same as with gcc on 386
(APE shared memory on 32 bits, the tree's open list; notify's frame
alignment check). amd64 gpu
204/204. The guest and pmc tests build with the build's CC now (a clang tree
has no libgcc.a).


## Part 8: the system builds itself with clang (2026-11-27)

`objtype=amd64 CC=clang sys/src/build/host/guest/build-self.sh` (tree main): the
native clang, lld and LLVM's binutils of `out/amd64` build the whole tree in a
9space guest, as `CC=x86_64-unknown-plan9-clang build.exe` does on Linux:
857 files, check-install ok. 9769 objects are byte-identical to the Linux build
(stripped of debug information and notes), 100 differ, none by the compiler:
yacc's and lex's output (plan9port's yacc on Linux, the native one in the
guest) and the programs holding it, absolute build paths in Mesa's objects
(`/n/src9` against the tree's path), cwfs's `conf.o` (a date) and the kernel's
`pc64.o` (the length of the bootfs it embeds).

What it took:

- `build.sh native` installs LLVM's binutils too: `llvm-ar`, `llvm-nm`,
  `llvm-objcopy`, and `llvm-ranlib`, `llvm-strip` as copies (they take their mode
  from their name; Plan 9 has no links). The build tool takes them for
  `TOOLSET=clang`.
- The tree's build steps for 9space (`sys/src/build/step/rc`) take compiler and
  tools from the toolset (`lib.rc`, the rc twin of `lib/target.sh`); `cargo.rc`
  links with clang++; `build-self.sh` and `mkself.rc` take `CC`.
- Bugs the run found, none in the clang port: 9front's `mkrunetype.c` shifted
  code points into an int and then read its table below its start (with
  clang's layout a fixed point: the program never ended; upstream 0075);
  gencmds gave `cmd/cc` a compiler's `enam.c` step; the guest lacked the tree's
  `/sys/src` (APE's `zlib.h` includes from there) and an installed
  `/$objtype/bin/build` (no Go in the guest); the disk image was opened before
  the host had written it.
- The native toolchains are relinked against APE's `libap` whenever it changes
  (`stage-dist.sh` refuses older ones: `apefresh`).

The guest has no Rust: the Rust programs are reported `norust`, as with gcc.


## Part 9: #pragma varargck (2026-11-28)

clang checks Plan 9's print formats as kencc does (llvm-project patch 0013,
written from what `sys/src/cmd/cc/dpchk.c` does): a pragma handler for Plan 9
targets (Parse, `PragmaVarargckHandler`, no macro expansion in the pragma, as
kencc) and `SemaPlan9` (Sema), called from `CheckFunctionCall`.

- `argpos NAME N`: calls of NAME, its N-th argument a string literal, are
  checked; `type "FMT" TYPE[*...]`: the conversion FMT takes TYPE (`void`:
  no argument, as `%r`, `%%`); `flag 'c'`: c is a flag.
- A conversion's signature as kencc's getflag makes it: digits `. # u h + -`
  and the declared flags do not count, `l` is long, `ll` vlong, `z` vlong where
  a pointer is as wide as a vlong (long elsewhere), `*` takes an int or uint,
  `x` and `X` are `o`; the first other character is the verb (one from 512 up
  ends the conversion without one, as in kencc: dtracy's `%α`).
- Types as kencc's sametype: canonical, qualifiers do not count, `void *`
  matches any pointer at the top level. The pragma's type name is looked up at
  file scope when a call is checked (a typedef declared after the pragma
  counts). kencc's enums are int: an enum no wider than int is checked as int
  (gcc and clang give an enum without negative values unsigned int), a wider
  one by its integer type.
- kencc's warnings and words under `-Wplan9-format` (in `-Wformat`, on by
  default as kencc's `-F` is in 9front's mkfiles); a malformed pragma is
  `syntax in '#pragma varargck'` (`-Wignored-pragmas`).
- Test: `clang/test/Sema/plan9-varargck.c` (x86_64, i686, aarch64, riscv64 plan9;
  Linux: no pragma, no warning).

The whole amd64 tree with it (tree-clang at main ec670b789, `build.exe` without
-D): 857 files, 274 warnings (cache/clang/varargck-amd64-warnings.txt; made before the enum rule, dtracy's `%α` and `%t` ones are gone since). Most are real for gcc and clang,
whose long, size_t and ptrdiff_t are 64 bits where kencc's long is 32: `%d` for
a `sizeof`, a pointer difference or a `ulong`; cwfs's `Timet` (s32int since the
gcc port) for `time()`'s long; `%x` for a `char *`. Open:
- the tree's own mismatches, to fix in the tree. Most are 9front code, so
  each fix is a change against `front` and goes where its cause is
  (tree/CLAUDE.md, dist/docs/upstream.md):
  - a mismatch kencc's own types have too, such as `%x` for a pointer, is a
    9front bug. It goes on `upstream`, one commit each, and on `gcc`;
  - a mismatch that exists only because gcc and clang use other type widths
    is about the port. It goes on `gcc`, kept minimal for `git diff front gcc`.
    Examples: `%d` for a 64-bit `sizeof`, ptrdiff_t or ulong; aan.c's enum
    that an `LL` value makes long; cwfs's Timet;
  - code only `main` has, such as the GPU stack, wsys or ui, is fixed on `main`.

  kencc never reports the second kind, so those fixes do not go to 9front.

  The amd64 list sorted this way (2026-11-28; cache/clang/varargck-sorted.md,
  made by cache/clang/sort/; kencc's warnings from cache/cli/mkkencc.log):
  - upstream: 10 places. tr2post's pointers for `%x`, text2post's double
    for `%s`, p9bitpost's and cpiofs's uchar * for `%s`, and ethervgbe's
    uintptr for `%ulx`. Kencc has the same types here, but the postscript
    mkfiles build without `-F`, and the pc64 kernel config has no ethervgbe;
  - gcc: 221 hits at 138 places:
    - 87 have the same width but another type name, such as `%zd` for a
      ptrdiff_t (long) where intptr is long long: no effect at run time;
    - 114 pass a 64-bit value for a 32-bit conversion. Most are a `sizeof`
      (int with kencc) or an enum that holds a ULL member, which makes the
      whole enum 64 bits with gcc. On 386 the arguments after it shift;
    - 19 pass a 32-bit value for a 64-bit conversion: types the port made
      s32int (6l/7l/8l's Ieee, nusb/disk, scat, cwfs). Since that change
      kencc warns there too, and dossrv's enum constants do the same;
    - cifs's long double, which is 80 bits with gcc;
  - main: 6 places (devswap, acpi, intel, p9dev). kencc also warns in two
    main files that clang passes: wifi.c and virtiogpu.c;
  - 29 are APE libbio/libsec (`-Wno-plan9-format`; the build is gcc's), and
    8 were dtracy's enums, which the enum rule since removes.
  Only amd64 was checked; the clang tree build covered no other arch.
  On 386 such a fix still matters: a vlong passed where the format reads a
  long shifts every argument after it;
- APE's libbio and libsec are built by 9front without `-F` (their mkfiles set
  CFLAGS without it) but have the argpos pragmas without APE type prototypes:
  every `%r` and `%d` there warns. The build should give such directories
  `-Wno-plan9-format`, as their mkfiles do for kencc.


## 2026-12-02: --build-id=sha1

The Plan 9 driver (ToolChains/Plan9.cpp, llvm-project 0014) passes
`--build-id=sha1` to every link but `-r`, as gcc does (toolchain/gcc
8478685). sha1 is used, not lld's default 8-byte id, because Mesa's hasvk
requires 20 bytes. The tree's plan9.ld keeps the note; Mesa's plan9
dl_iterate_phdr gives it to Mesa instead of hashing the text. Takes effect
with a rebuilt clang.
