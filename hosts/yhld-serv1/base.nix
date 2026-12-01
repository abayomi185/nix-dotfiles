# Everything that is safe to boot on YHLD-SERV1 without touching its disks.
# Shared by the installed system (./default.nix) and the USB trial image.
{
  imports = [
    ./configuration.nix
    ./hardware-configuration.nix
    ./networking.nix
    ./storage-base.nix
    ./gpu.nix
    ./incus.nix
    ./instance-tools.nix
  ];
}
