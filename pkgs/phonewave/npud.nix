# Phonewave's npud (MIT): the NPU inference daemon for games. It serves FSR
# 4.1.1 INT8 upscaling and RIFE v4.22-lite frame generation on the HTP over
# the abstract socket @denial-npud and the filesystem socket /run/npud/socket
# (for sandboxed clients), to denial-gaming's denial-ffx layer and Gamescope.
#
# The source is the integration fork recompithecus/phonewave (../../flake.nix):
# upstream with local/npud-socket-path and local/npud-context-binary.
# `make check` runs its socket and context-request tests.
#
# Built against the QNN headers (../qnn/headers.nix); at run time it opens
# libQnnHtp from --qnn DIR (../../modules/npud.nix gives the QNN runtime)
# and libcdsprpc by bare name, which the RUNPATH added here finds.
# npud-test is upstream's test client (PING, an FSR 4 session, runs);
# npud-ctx-test loads a context binary, prints its tensors and times runs.
{
  lib,
  stdenv,
  qnnHeaders,
  fastrpc,
  src,
}:
stdenv.mkDerivation {
  pname = "npud";
  version = "0-unstable-2026-12-21";
  src = "${src}/services/dsp/npud";

  # QAIRT 2.51's QnnHtpPerfInfrastructure.h uses static_assert without
  # <assert.h>; C11 spells it _Static_assert (upstream builds with the
  # 2.44 headers, which lack it).
  env.NIX_CFLAGS_COMPILE = "-Dstatic_assert=_Static_assert";

  makeFlags = [
    "CROSS_CC=${stdenv.cc.targetPrefix}cc"
    "QAIRT_ROOT=${qnnHeaders}"
  ];

  # tests/test_listen.c: the listening sockets, no NPU needed.
  doCheck = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 npud $out/bin/npud
    install -Dm755 npud-test $out/bin/npud-test
    install -Dm755 npud-ctx-test $out/bin/npud-ctx-test
    install -Dm644 npud.service $out/share/doc/npud/npud.service
    install -Dm644 README.md $out/share/doc/npud/README.md
    runHook postInstall
  '';

  postFixup = ''
    patchelf --add-rpath ${fastrpc}/lib $out/bin/npud
  '';

  meta = {
    description = "Phonewave's Hexagon NPU inference daemon (QNN HTP over FastRPC)";
    homepage = "https://github.com/denialwm/phonewave/tree/main/services/dsp/npud";
    # npud is MIT; the QNN headers it is built with are Qualcomm's.
    license = [
      lib.licenses.mit
      lib.licenses.unfree
    ];
    platforms = [ "aarch64-linux" ];
    mainProgram = "npud";
  };
}
