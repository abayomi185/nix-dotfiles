# Data disks of the installed system. The rules that keep every other disk
# untouched are in storage-base.nix; the guest pool is in guest-pool.nix.
let
  bulk = dataset: {
    device = "yhlp-bulk1/${dataset}";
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

    # The HDD pool. `data` and `media` keep the paths NFS clients and k8s PVs use. The
    # directories under them must be plain ones: a btrfs subvolume passes for
    # a mounted filesystem, and NFS would serve it without the JBOD
    # (shares.nix).
    "/mnt/mofp0/data" = bulk "data";
    "/mnt/mopower/swarm-data" = bulk "media";
    "/mnt/yhlp-bulk1/backups" = bulk "backups";
    "/mnt/yhlp-bulk1/games" = bulk "games";
    "/mnt/yhlp-bulk1/timemachine" = bulk "timemachine";
  };

  # ── HDD pool ────────────────────────────────────────────────────────────
  # RAIDZ2 on the eight SAS drives of the external JBOD, which has its own
  # power: switch it on before the host. Every dataset is `mountpoint=legacy`
  # and mounted above: as mount units, their users can tell when they are
  # missing.
  boot.zfs.extraPools = ["yhlp-bulk1"];

  # Not `timemachine`: it keeps its own history, and snapshots would count
  # against its quota.
  services.sanoid = {
    enable = true;
    interval = "daily";
    datasets = {
      "yhlp-bulk1/data" = keepDaily 30;
      "yhlp-bulk1/backups" = keepDaily 30;
      "yhlp-bulk1/games" = keepDaily 7;
      "yhlp-bulk1/media" = keepDaily 7;
    };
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
