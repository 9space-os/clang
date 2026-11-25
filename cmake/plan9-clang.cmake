# CMake toolchain file: 9front (Plan 9) programs and libraries built by the
# cross clang (build/host) against the sysroot build/$objtype/sysroot.
# The platform (Platform/Plan9.cmake: unix-like, static only) is
# toolchain/rust's ($RUST_DIR/cmake), as for Rust's LLVM.
#
# Environment: CLANG9HOST (build/host), CLANG9SYSROOT (build/$objtype/sysroot),
# CLANG9TRIPLE (x86_64-unknown-plan9, ...), RUST_DIR.
set(CMAKE_SYSTEM_NAME Plan9)
list(APPEND CMAKE_MODULE_PATH "$ENV{RUST_DIR}/cmake")
if("$ENV{CLANG9TRIPLE}" MATCHES "^x86_64")
	set(CMAKE_SYSTEM_PROCESSOR x86_64)
elseif("$ENV{CLANG9TRIPLE}" MATCHES "^i686")
	set(CMAKE_SYSTEM_PROCESSOR i686)
elseif("$ENV{CLANG9TRIPLE}" MATCHES "^aarch64")
	set(CMAKE_SYSTEM_PROCESSOR aarch64)
endif()
set(CMAKE_C_COMPILER "$ENV{CLANG9HOST}/bin/clang")
set(CMAKE_CXX_COMPILER "$ENV{CLANG9HOST}/bin/clang++")
set(CMAKE_ASM_COMPILER "$ENV{CLANG9HOST}/bin/clang")
set(CMAKE_C_COMPILER_TARGET "$ENV{CLANG9TRIPLE}")
set(CMAKE_CXX_COMPILER_TARGET "$ENV{CLANG9TRIPLE}")
set(CMAKE_ASM_COMPILER_TARGET "$ENV{CLANG9TRIPLE}")
set(CMAKE_SYSROOT "$ENV{CLANG9SYSROOT}")
set(CMAKE_AR "$ENV{CLANG9HOST}/bin/llvm-ar" CACHE FILEPATH "" FORCE)
set(CMAKE_RANLIB "$ENV{CLANG9HOST}/bin/llvm-ranlib" CACHE FILEPATH "" FORCE)
set(CMAKE_NM "$ENV{CLANG9HOST}/bin/llvm-nm" CACHE FILEPATH "" FORCE)
set(CMAKE_OBJCOPY "$ENV{CLANG9HOST}/bin/llvm-objcopy" CACHE FILEPATH "" FORCE)
set(CMAKE_STRIP "$ENV{CLANG9HOST}/bin/llvm-strip" CACHE FILEPATH "" FORCE)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
