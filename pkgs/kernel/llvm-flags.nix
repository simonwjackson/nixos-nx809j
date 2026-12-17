# `make ARCH=arm64 LLVM=1`, as the port's and Perpetua's builds run it:
# clang, ld.lld and the LLVM binutils for the target, clang for the host
# tools. nixpkgs' kernel builder passes CC, LD, AR, ... from the stdenv
# (GNU); these, later on the make command line, override them. `buildLlvm`
# is the build machine's llvmPackages.
buildLlvm: [
  "LLVM=1"
  "CC=${buildLlvm.clang-unwrapped}/bin/clang"
  "LD=${buildLlvm.bintools-unwrapped}/bin/ld.lld"
  "AR=${buildLlvm.bintools-unwrapped}/bin/llvm-ar"
  "NM=${buildLlvm.bintools-unwrapped}/bin/llvm-nm"
  "STRIP=${buildLlvm.bintools-unwrapped}/bin/llvm-strip"
  "OBJCOPY=${buildLlvm.bintools-unwrapped}/bin/llvm-objcopy"
  "OBJDUMP=${buildLlvm.bintools-unwrapped}/bin/llvm-objdump"
  "READELF=${buildLlvm.bintools-unwrapped}/bin/llvm-readelf"
  "HOSTCC=${buildLlvm.clang}/bin/clang"
  "HOSTCXX=${buildLlvm.clang}/bin/clang++"
  "HOSTAR=${buildLlvm.bintools-unwrapped}/bin/llvm-ar"
  "HOSTLD=${buildLlvm.bintools}/bin/ld.lld"
]
