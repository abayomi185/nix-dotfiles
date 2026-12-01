# Data disks and the guest pool of the installed system. The rules that keep
# every other disk untouched are in storage-base.nix.
{
  # ── Existing data disks ─────────────────────────────────────────────────
  # Same UUIDs, paths and options as the Proxmox fstab: the paths are baked
  # into NFS exports and k8s PVs. `mobackup` is dropped (disk absent).
  fileSystems = {
    # btrfs across three NVMe; systemd waits for all members.
    # NOTE: `nofail` is not in the Proxmox fstab. Without it a missing member
    # stops the boot in emergency mode with no SSH; with it the host comes up
    # and the shares refuse to start (RequiresMountsFor in shares.nix).
    "/mnt/mofp0" = {
      device = "/dev/disk/by-uuid/4451c98c-4577-43ab-b4c2-59832905d010";
      fsType = "btrfs";
      options = ["noatime" "ssd" "discard" "space_cache=v2" "compress=zstd" "nofail"];
    };
    "/mnt/mospeed" = {
      device = "/dev/disk/by-uuid/1cb8cc68-2bc6-475b-974a-16ed936b0ae2";
      fsType = "ext4";
      options = ["nosuid" "nodev" "nofail"];
    };
    "/mnt/mopower" = {
      device = "/dev/disk/by-uuid/b681c04b-c8e2-4955-aef8-76293996c52e";
      fsType = "ext4";
      options = ["nosuid" "nodev" "nofail"];
    };
    "/mnt/mocrucial" = {
      device = "/dev/disk/by-uuid/66ff7891-3957-4336-a29c-887db3576ca7";
      fsType = "ext4";
      options = ["nosuid" "nodev" "nofail"];
    };
  };

  # ── Guest pool ──────────────────────────────────────────────────────────
  # Pool `ssd` is created by disko (disko-config.nix). Incus gets a dataset,
  # never a block device: a block device as `source` would be formatted.
  boot.zfs.extraPools = ["ssd"];
  virtualisation.incus.preseed.storage_pools = [
    {
      name = "default";
      driver = "zfs";
      config.source = "ssd/incus";
    }
  ];
  systemd.services.incus = {
    requires = ["zfs-import-ssd.service"];
    after = ["zfs-import-ssd.service"];
  };

  # ── Maintenance ─────────────────────────────────────────────────────────
  # Monthly. mofp0 has no redundancy (data profile `single`), so a scrub
  # only detects damage; it had never been scrubbed on Proxmox.
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = ["/mnt/mofp0"];
  };
  services.zfs.autoScrub.enable = true;

  # Results go to the journal and logged-in terminals.
  # TODO(D8): mail alerts need a host key in nix-secrets for msmtp.
  services.smartd = {
    enable = true;
    # Short self-test Sundays 02:00, long test on the 15th 03:00.
    defaults.autodetected = "-a -s (S/../../7/02|L/../15/./03)";
  };
}
