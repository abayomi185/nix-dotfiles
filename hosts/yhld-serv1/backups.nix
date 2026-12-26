# Second copy of guest disks, off the guest pool. The first line of defence
# is the daily snapshot schedule in the `default` profile (incus.nix), but
# snapshots share a disk with what they protect.
{config, ...}: let
  backupDir = "/mnt/yhlp-bulk1/backups/incus";
  keep = 2;
in {
  # Exports every instance with `user.backup=true` (instances.nix).
  systemd.services.incus-export = {
    description = "Export Incus instances to ${backupDir}";
    startAt = "Sun 04:00";
    after = ["incus.service"];
    # Never fill the boot disk if the HDD pool is missing.
    unitConfig.RequiresMountsFor = "/mnt/yhlp-bulk1/backups";
    path = [config.virtualisation.incus.clientPackage];
    serviceConfig.Type = "oneshot";
    script = ''
      mkdir -p ${backupDir}
      status=0
      # On its own line so a failing `incus list` fails the unit.
      names=$(incus list --format csv --columns n user.backup=true)
      for name in $names; do
        target=${backupDir}/$name-$(date +%F).tar.zst
        if incus export "$name" "$target.partial" --instance-only --compression zstd; then
          mv "$target.partial" "$target"
          # Dated names sort oldest first.
          ls ${backupDir}/"$name"-*.tar.zst | head -n -${toString keep} | xargs -r rm --
        else
          rm -f "$target.partial"
          status=1
        fi
      done
      exit $status
    '';
  };
}
