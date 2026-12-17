# The QNN C API headers (QAIRT 2.51, QNN API 2.40), for programs that
# build against QNN: npud (../phonewave/npud.nix).
#
# Qualcomm publishes these headers in its own public repository
# github.com/qualcomm/geniex-qairt-plugin, directory qnn-api/include,
# "extracted verbatim from the QAIRT SDK" (qnn-api/README.md there). They
# keep Qualcomm's "Confidential and Proprietary" marking and the QAIRT SDK
# licence, not the repository's BSD-3-Clause, so this package is unfree.
# The full SDK needs a Qualcomm login; this repository does not.
#
# Layout: include/QNN/{*.h,HTP/,System/}, the SDK's own layout (the
# repository drops the QNN/ level).
#
# Fetched here, not as a flake input: the repository is 840 MB (bundled
# runtimes); a sparse, blob-less checkout takes only the headers.
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:
stdenvNoCC.mkDerivation {
  pname = "qnn-headers";
  version = "2.51.0.260929";

  src = fetchFromGitHub {
    owner = "qualcomm";
    repo = "geniex-qairt-plugin";
    rev = "33efbf95624e58adbffac7d70090920603753acc";
    sparseCheckout = [ "qnn-api/include" ];
    hash = "sha256-gaNIvqL+pvt96p9u+4Ql9nIPDWFAW19ypEuXnNdcDL4=";
  };

  dontConfigure = true;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    mkdir -p $out/include/QNN $out/share/doc/qnn-headers
    cp -r qnn-api/include/HTP qnn-api/include/System qnn-api/include/*.h $out/include/QNN/
    cp qnn-api/README.md $out/share/doc/qnn-headers/
    grep -q 'v2.51.0' $out/include/QNN/QnnSdkBuildId.h
    runHook postInstall
  '';

  meta = {
    description = "Qualcomm QNN C API headers (QAIRT SDK), as Qualcomm publishes them on GitHub";
    homepage = "https://github.com/qualcomm/geniex-qairt-plugin/tree/main/qnn-api";
    license = lib.licenses.unfree;
    platforms = lib.platforms.all;
  };
}
