# Guest storage: ZFS pool `ssd` on the SN5100, made by disko
# (disko-config.nix).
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
