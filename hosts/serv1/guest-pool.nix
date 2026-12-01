# Guest storage of the installed system: ZFS pool `ssd` on the SN5100, made
# by disko (disko-config.nix). Every boot entry that runs Incus must import
# this module: /var/lib/incus is shared between entries, and preseed fails if
# the pool it declares differs from the one Incus already has.
{
  boot.zfs.extraPools = ["ssd"];
  # Incus gets a dataset, never a block device: a block device as `source`
  # would be formatted.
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

  services.zfs.autoScrub.enable = true;
}
