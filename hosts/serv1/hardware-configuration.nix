# Supermicro H11SSL-i, EPYC 7532. Written from the Proxmox inventory, not by
# nixos-generate-config. Filesystems live in disko-config.nix and storage.nix.
{lib, ...}: {
  boot.initrd.availableKernelModules = [
    "nvme"
    "ahci"
    "mpt3sas"
    "xhci_pci"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = ["kvm-amd"];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
