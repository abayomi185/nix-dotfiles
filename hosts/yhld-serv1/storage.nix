# Data disks of the installed system. The rules that keep every other disk
# untouched are in storage-base.nix; the guest pool is in guest-pool.nix.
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
    # At its old path, which NFS clients and k8s PVs use. The directory under
    # it must be a plain one: a btrfs subvolume passes for a mounted
    # filesystem, and NFS would serve it without the JBOD (shares.nix).
    "/mnt/mofp0/data" = {
      device = "yhlp-bulk1/data";
      fsType = "zfs";
      options = ["nofail"];
    };
    "/mnt/yhlp-bulk1/timemachine" = {
      device = "yhlp-bulk1/timemachine";
      fsType = "zfs";
      options = ["nofail"];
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

  # ── HDD pool ────────────────────────────────────────────────────────────
  # RAIDZ2 on the eight SAS drives of the external JBOD, which has its own
  # power: switch it on before the host. Datasets mount themselves under
  # /mnt/yhlp-bulk1, except the shared ones below (`mountpoint=legacy`): as
  # mount units, the shares can tell when they are missing.
  boot.zfs.extraPools = ["yhlp-bulk1"];

  # ── Maintenance ─────────────────────────────────────────────────────────
  # Monthly. mofp0 has no redundancy (data profile `single`), so a scrub
  # only detects damage; it had never been scrubbed on Proxmox.
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = ["/mnt/mofp0"];
  };

  # Results go to the journal and logged-in terminals.
  # TODO(D8): mail alerts need a host key in nix-secrets for msmtp.
  services.smartd = {
    enable = true;
    # Short self-test Sundays 02:00, long test on the 15th 03:00.
    defaults.autodetected = "-a -s (S/../../7/02|L/../15/./03)";
  };
}
