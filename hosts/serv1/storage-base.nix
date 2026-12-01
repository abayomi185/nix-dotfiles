# Storage rules that hold on every boot of this box, trial image included:
# nothing on a disk is activated, imported or mounted unless it is named.
{
  # ── LVM ─────────────────────────────────────────────────────────────────
  # The Kingston holds VG `pve` (Proxmox root and every guest disk) and must
  # stay untouched for rollback. No LV is activated at boot; serv1-import-disk
  # activates one at a time, and anything in `pve` only ever read-only.
  # NOTE: remove once the Kingston is retired.
  boot.initrd.services.lvm.enable = false;
  environment.etc."lvm/lvm.conf".text = ''
    global/event_activation = 0
    activation/auto_activation_volume_list = []
    activation/read_only_volume_list = ["pve"]
  '';
  # thin_check and friends, needed to activate a thin LV by hand.
  services.lvm.boot.thin.enable = true;

  # ── ZFS ─────────────────────────────────────────────────────────────────
  # Only pools named in boot.zfs.extraPools are imported.
  boot.supportedFilesystems = ["zfs"];
  networking.hostId = "28034d57";
  # Root is ext4; also the 26.11 default.
  boot.zfs.forceImportRoot = false;
  # ARC only caches guest disks, and guests keep their own page cache. Cap it
  # at 8 GiB (default: half of RAM) so it does not compete with guest memory.
  boot.extraModprobeConfig = ''
    options zfs zfs_arc_max=${toString (8 * 1024 * 1024 * 1024)}
  '';
}
