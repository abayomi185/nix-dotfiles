# Disk layout (disko). Only the WD Blue SN5100 is ever partitioned: the
# Kingston (Proxmox + guest disks) and the data disks are not listed here, so
# disko cannot touch them.
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-WD_Blue_SN5100_2TB_254578801216";
      content = {
        type = "gpt";
        partitions = {
          esp = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = ["umask=0077"];
            };
          };
          root = {
            size = "128G";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/";
            };
          };
          # Not 100%: the whole layout (889G) fits the 931G Kingston, so the
          # host can move there once Proxmox is gone and free the SN5100
          # (homelab runbook, "Moving to the Kingston").
          zfs = {
            size = "760G";
            content = {
              type = "zfs";
              pool = "yhlp-gues1";
            };
          };
        };
      };
    };

    # Guest storage. Imported by name in storage.nix; nothing is mounted.
    zpool."yhlp-gues1" = {
      type = "zpool";
      options = {
        ashift = "12";
        autotrim = "on";
      };
      rootFsOptions = {
        mountpoint = "none";
        compression = "lz4";
        atime = "off";
        xattr = "sa";
        acltype = "posixacl";
      };
      # Handed to Incus as its storage pool; Incus owns everything below it.
      datasets.incus = {
        type = "zfs_fs";
        options.mountpoint = "none";
      };
    };
  };
}
