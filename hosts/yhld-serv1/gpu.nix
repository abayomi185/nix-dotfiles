# RTX 3090: passed through to the knode6 VM (instances.nix), which runs the
# NVIDIA driver itself. The host never loads a GPU driver: vfio-pci claims
# both functions (VGA and HDMI audio) at boot, before nouveau or
# snd_hda_intel can.
{
  boot.initrd.kernelModules = ["vfio_pci" "vfio" "vfio_iommu_type1"];
  boot.kernelParams = ["vfio-pci.ids=10de:2204,10de:1aef"];
  boot.blacklistedKernelModules = ["nouveau"];
}
