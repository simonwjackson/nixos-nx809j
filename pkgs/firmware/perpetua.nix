# The names linux-perpetua's nx809j tree and drivers ask for, pointing at the
# phone's own firmware (./default.nix), docs/perpetua.md "Firmware":
#
#   qcom/kaanapali/nubia/nx809j/{adsp,cdsp,modem,ipa_fws}{,_dtb}.mdt
#       the squashed .mbn: the MDT loader takes every segment from the one
#       file when it holds them
#   qcom/kaanapali/nubia/nx809j-vendor/*      vendor/firmware's files
#   ath12k/WCN7860/hw2.0/*                    the Wi-Fi files of PEACH/hw2.0
#   qcom/gen80200_{gmu.bin,sqe.fw,aqe.fw}     the stock GPU microcode (GMU
#       5.3.39, what Perpetua's gpu-acd.md was measured with, as Phonewave's
#       tail carries it; not linux-firmware's 5.3.23)
#
# Only links: the files stay in the device firmware's output, which this
# output refers to. It is as proprietary as that one.
{
  runCommand,
  # The phone's firmware (hardware.nx809j.firmware.package).
  deviceFirmware,
}:
runCommand "nx809j-perpetua-firmware-names"
  {
    preferLocalBuild = true;
    allowSubstitutes = false;
  }
  ''
    src=${deviceFirmware}/lib/firmware
    fw=$out/lib/firmware
    dev=qcom/kaanapali/nubia/nx809j
    mkdir -p $fw/$dev $fw/$dev-vendor $fw/ath12k/WCN7860/hw2.0

    for name in adsp adsp_dtb cdsp cdsp_dtb modem modem_dtb ipa_fws; do
      test -s $src/$dev/$name.mbn
      ln -s $src/$dev/$name.mbn $fw/$dev/$name.mdt
    done
    for name in gen80200_zap.mbn vpu40_2v.mbn aw88461_acf.bin aw9620x_reg_0.bin aw9620x_reg_1.bin; do
      test -s $src/$dev/$name
      ln -s $src/$dev/$name $fw/$dev-vendor/$name
    done
    for f in $src/ath12k/PEACH/hw2.0/*; do
      ln -s $f $fw/ath12k/WCN7860/hw2.0/
    done
    test -e $fw/ath12k/WCN7860/hw2.0/amss.bin
    gpu=${deviceFirmware}/share/qcom/kaanapali/Nubia/NX809J-gpu
    mkdir -p $fw/qcom
    for name in gen80200_gmu.bin gen80200_sqe.fw gen80200_aqe.fw; do
      test -s $gpu/$name
      ln -s $gpu/$name $fw/qcom/$name
    done
    # Perpetua's ath12k asks for qdss.cfg, and stops without it.
    ln -s $src/ath12k/PEACH/hw2.0/qdss_trace_config.cfg $fw/ath12k/WCN7860/hw2.0/qdss.cfg
  ''
