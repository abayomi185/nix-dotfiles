# Data disks of the installed system. The rules that keep every other disk
# untouched are in storage-base.nix; the guest pool is in guest-pool.nix.
let
  dataset = name: {
    device = name;
    fsType = "zfs";
    options = ["nofail"];
  };
  keepDaily = days: {
    autosnap = true;
    autoprune = true;
    hourly = 0;
    daily = days;
    monthly = 0;
    yearly = 0;
  };
in {
  # ── Mounts ──────────────────────────────────────────────────────────────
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

    # ZFS. What NFS clients and k8s PVs use keeps its old path. The directories
    # under those must be plain ones: a btrfs subvolume passes for a mounted
    # filesystem, and NFS would serve it without the pool (shares.nix).
    "/mnt/mofp0/kubernetes" = dataset "yhlp-fast1/kubernetes";
    "/mnt/mofp0/data" = dataset "yhlp-bulk1/data";
    "/mnt/mopower/swarm-data" = dataset "yhlp-bulk1/media";
    "/mnt/yhlp-bulk1/backups" = dataset "yhlp-bulk1/backups";
    "/mnt/yhlp-bulk1/games" = dataset "yhlp-bulk1/games";
    "/mnt/yhlp-bulk1/timemachine" = dataset "yhlp-bulk1/timemachine";
  };

  # ── Pools ───────────────────────────────────────────────────────────────
  # `yhlp-bulk1`: RAIDZ2 on the eight SAS drives of the external JBOD, which has
  # its own power: switch it on before the host. `yhlp-fast1`: NVMe.
  # Every dataset in use is `mountpoint=legacy` and mounted above: as mount
  # units, their users can tell when they are missing.
  boot.zfs.extraPools = ["yhlp-bulk1" "yhlp-fast1"];

  # Not `timemachine`: it keeps its own history, and snapshots would count
  # against its quota.
  services.sanoid = {
    enable = true;
    datasets = {
      "yhlp-fast1/kubernetes" = keepDaily 7 // {hourly = 24;};
      "yhlp-bulk1/replica/kubernetes" = keepDaily 30 // {autosnap = false;};
      "yhlp-bulk1/data" = keepDaily 30;
      "yhlp-bulk1/backups" = keepDaily 30;
      "yhlp-bulk1/games" = keepDaily 7;
      "yhlp-bulk1/media" = keepDaily 7;
    };
  };

  # Hourly copy of the snapshots to the HDD pool.
  services.syncoid = {
    enable = true;
    commands."yhlp-fast1/kubernetes".target = "yhlp-bulk1/replica/kubernetes";
    # The module's defaults plus `destroy`. Without it syncoid can't remove its
    # old snapshots from the copy, and only logs a warning.
    localTargetAllow = ["change-key" "compression" "create" "destroy" "mount" "mountpoint" "receive" "rollback"];
  };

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
