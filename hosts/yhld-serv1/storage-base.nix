# Nothing on a disk is activated, imported or mounted unless it is named.
{
  # ── ZFS ─────────────────────────────────────────────────────────────────
  # Only pools named in boot.zfs.extraPools are imported.
  boot.supportedFilesystems = ["zfs"];
  networking.hostId = "28034d57";
  # Root is ext4; still defaults to true (with a warning) on 26.11.
  boot.zfs.forceImportRoot = false;
  # Cap the ARC at 8 GiB (default: half of RAM) so it does not compete with
  # guest memory.
  boot.extraModprobeConfig = ''
    options zfs zfs_arc_max=${toString (8 * 1024 * 1024 * 1024)}
  '';
}
