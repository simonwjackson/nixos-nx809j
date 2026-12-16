# The AudioReach topology (the ADSP's audio graph), built as the port's
# scripts/build-topology.sh builds it:
#
#   m4 -I "$LIB" -D NX809J_SPK_SD_LINE=SD_LINE_IDX_I2S_$SD_LINE \
#     audio/topology/Nubia-NX809J.m4 > Nubia-NX809J.conf
#   alsatplg -c Nubia-NX809J.conf -o Nubia-NX809J-tplg.bin
#
# with SD_LINE=SD1 (its default: the speakers are on primary MI2S data line
# SD1) and LIB the m4 library of infiniti-mainline/audioreach-topology. The
# port clones that library unpinned (tools/dl/infiniti-tplg); here it is
# pinned as a flake input. The m4 file comes
# from the port input.
#
# Built from source, so it is redistributable and goes in the closure as
# qcom/kaanapali/Nubia-NX809J-tplg.bin (scripts/firmware-files.sh).
{
  runCommand,
  m4,
  alsa-utils,
  # infiniti-mainline/audioreach-topology (flake input nx809j-audioreach).
  library,
  # The port's audio/topology/Nubia-NX809J.m4.
  m4File,
}:
let
  sdLine = "SD1";
in
runCommand "nx809j-audio-topology"
  {
    nativeBuildInputs = [
      m4
      alsa-utils
    ];
  }
  ''
    m4 -I ${library} -D NX809J_SPK_SD_LINE=SD_LINE_IDX_I2S_${sdLine} \
      ${m4File} > Nubia-NX809J.conf
    mkdir -p $out/lib/firmware/qcom/kaanapali
    alsatplg -c Nubia-NX809J.conf -o $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-tplg.bin
    test -s $out/lib/firmware/qcom/kaanapali/Nubia-NX809J-tplg.bin
  ''
