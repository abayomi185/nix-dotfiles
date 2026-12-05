# Disk layout (disko). Only the Kingston is ever partitioned: the data disks
# and the other NVMe drives are not listed here, so disko cannot touch them.
{
  disko.devices = {
    disk.main = {
      type = "disk";
      device = "/dev/disk/by-id/nvme-KINGSTON_SA2000M81000G_50026B7685016BB8";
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
          # Not 100%: sized on the 2 TB SN5100 the host was installed on and
          # cloned from.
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
