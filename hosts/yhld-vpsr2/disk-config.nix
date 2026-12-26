# Disk layout for YHLD-VPSR2 (Hetzner Cloud CX33, x86_64).
#
# Hetzner Cloud x86 boots in legacy BIOS mode by default; the 1M EF02 BIOS boot
# partition + 500M ESP supports both BIOS and UEFI boot. Verify the boot disk
# device (`/dev/sda` vs `/dev/vda`) with `lsblk` in Rescue Mode before install.
{lib, ...}: {
  disko.devices = {
    disk.main = {
      device = lib.mkDefault "/dev/sda";
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          boot = {
            name = "boot";
            size = "1M";
            type = "EF02";
          };
          esp = {
            name = "ESP";
            size = "500M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
            };
          };
          root = {
            name = "root";
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
        };
      };
    };
  };
}
