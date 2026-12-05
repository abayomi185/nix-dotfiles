# Guest storage: ZFS pool `yhlp-gues1` on the Kingston, made by disko
# (disko-config.nix).
{
  boot.zfs.extraPools = ["yhlp-gues1"];
  # Incus gets a dataset, never a block device: a block device as `source`
  # would be formatted.
  virtualisation.incus.preseed.storage_pools = [
    {
      name = "default";
      driver = "zfs";
      config.source = "yhlp-gues1/incus";
    }
  ];
  systemd.services.incus = {
    requires = ["zfs-import-yhlp-gues1.service"];
    after = ["zfs-import-yhlp-gues1.service"];
  };

  services.zfs.autoScrub.enable = true;
}
