# Guest storage: Incus pool `fast1`, a dataset on the mirrored NVMe pool
# (storage.nix).
{
  # Incus gets a dataset, never a block device: a block device as `source`
  # would be formatted.
  virtualisation.incus.preseed.storage_pools = [
    {
      name = "fast1";
      driver = "zfs";
      config.source = "yhlp-fast1/incus";
    }
  ];
  systemd.services.incus = {
    requires = ["zfs-import-yhlp-fast1.service"];
    after = ["zfs-import-yhlp-fast1.service"];
  };

  services.zfs.autoScrub.enable = true;
}
