# Operator commands for Incus instances. Preseed cannot declare instances, so
# `yhld-serv1.instances` is rendered to JSON and applied by hand; nothing here
# runs at boot.
#
#   yhld-serv1-instances diff  [name…]   declared vs live
#   yhld-serv1-instances apply [name…]   create if missing, else update
#   yhld-serv1-import-disk <source> <instance> [fuidshift range…]
{
  config,
  lib,
  pkgs,
  ...
}: let
  instancesFile = pkgs.writeText "yhld-serv1-instances.json" (builtins.toJSON config.yhld-serv1.instances);

  yhld-serv1-instances = pkgs.writeShellApplication {
    name = "yhld-serv1-instances";
    runtimeInputs = [config.virtualisation.incus.clientPackage pkgs.diffutils pkgs.jq];
    text = ''
      instances=${instancesFile}
      # Keys Incus maintains itself; apply must carry them over, not drop them.
      managed='^(volatile|image)\.'

      usage() {
        echo "usage: yhld-serv1-instances diff|apply [name…]" >&2
        exit 2
      }

      [ $# -ge 1 ] || usage
      action=$1
      shift
      if [ $# -eq 0 ]; then
        mapfile -t names < <(jq -r 'keys[]' "$instances")
      else
        names=("$@")
      fi

      declared() {
        jq -S --arg name "$1" '.[$name] | del(.type)' "$instances"
      }
      live() {
        incus query "/1.0/instances/$1"
      }
      exists() {
        incus query "/1.0/instances/$1" >/dev/null 2>&1
      }

      status=0
      for name in "''${names[@]}"; do
        if ! jq -e --arg name "$name" 'has($name)' "$instances" >/dev/null; then
          echo "$name: not declared in instances.nix" >&2
          exit 1
        fi

        case $action in
          diff)
            if ! exists "$name"; then
              echo "$name: missing, apply would create it"
              status=1
              continue
            fi
            live "$name" \
              | jq -S --arg managed "$managed" '{
                  description,
                  profiles,
                  config: (.config | with_entries(select(.key | test($managed) | not))),
                  devices
                }' \
              | diff -u --label "$name (live)" --label "$name (declared)" - <(declared "$name") \
              || status=1
            ;;
          apply)
            if exists "$name"; then
              live "$name" \
                | jq --arg managed "$managed" --slurpfile declared <(declared "$name") '
                    {architecture, ephemeral, stateful}
                    + $declared[0]
                    + {config: ((.config | with_entries(select(.key | test($managed)))) + $declared[0].config)}
                  ' \
                | incus config edit "$name"
              echo "$name: updated"
            else
              args=(--empty)
              if [ "$(jq -r --arg name "$name" '.[$name].type' "$instances")" = virtual-machine ]; then
                args+=(--vm)
              fi
              declared "$name" | incus create "''${args[@]}" "$name"
            fi
            ;;
          *)
            usage
            ;;
        esac
      done
      exit "$status"
    '';
  };

  yhld-serv1-import-disk = pkgs.writeShellApplication {
    name = "yhld-serv1-import-disk";
    runtimeInputs = [
      config.boot.zfs.package
      config.virtualisation.incus.clientPackage
      config.virtualisation.incus.package # fuidshift
      pkgs.diffutils
      pkgs.jq
      pkgs.lvm2
      pkgs.rsync
      pkgs.systemd
      pkgs.util-linux
    ];
    text = ''
      force=false
      if [ "''${1:-}" = --force ]; then
        force=true
        shift
      fi
      if [ $# -lt 2 ]; then
        cat >&2 <<'EOF'
      usage: yhld-serv1-import-disk [--force] <source> <instance> [fuidshift range…]

      Copies a Proxmox guest disk into an existing, stopped Incus instance.
        source    an LV as vg/lv (e.g. pve/vm-701-disk-1), or a raw image file
        instance  created beforehand with `yhld-serv1-instances apply`
        range     containers only: how the source's owners are shifted, e.g.
                  b:0:100000:65536 (the default when the rootfs is not owned
                  by uid 0); passed to `fuidshift -r`
      EOF
        exit 2
      fi
      source=$1
      name=$2
      shift 2
      [ "$(id -u)" = 0 ] || { echo "yhld-serv1-import-disk: must run as root" >&2; exit 1; }

      exec > >(tee -ia /var/log/yhld-serv1-import-disk.log) 2>&1
      log() {
        echo "$(date --iso-8601=seconds) $name: $*"
      }
      die() {
        log "error: $*"
        exit 1
      }

      instance=$(incus query "/1.0/instances/$name") || die "no such instance"
      [ "$(jq -r .status <<<"$instance")" = Stopped ] || die "instance is not stopped"
      # Incus sets this on first start: the instance has its own state now.
      if [ "$(jq -r '.config["volatile.last_state.power"] // empty' <<<"$instance")" != "" ] && ! $force; then
        die "instance has run under Incus; importing would overwrite it (--force to do it anyway)"
      fi
      type=$(jq -r .type <<<"$instance")
      pool=$(incus query "/1.0/storage-pools/$(jq -r .expanded_devices.root.pool <<<"$instance")")
      [ "$(jq -r .driver <<<"$pool")" = zfs ] || die "only zfs storage pools are supported"
      dataset=$(jq -r '.config["zfs.pool_name"]' <<<"$pool")

      lv=""
      zvol=""
      workdir=""
      cleanup() {
        if [ -n "$workdir" ]; then
          umount "$workdir/source" "$workdir/target" 2>/dev/null || true
          rmdir "$workdir/source" "$workdir/target" "$workdir" 2>/dev/null || true
        fi
        if [ -n "$zvol" ]; then
          zfs set volmode=none "$zvol" || true
        fi
        if [ -n "$lv" ]; then
          lvchange -an "$lv" && log "deactivated $lv"
        fi
      }
      trap cleanup EXIT

      # Proxmox LVs stay inactive (storage-base.nix): activate only this one,
      # and only if this run is what activated it, deactivate it afterwards.
      # LVM cannot activate a thin volume read-only (its pool would have to
      # be read-only too, which the kernel refuses), so the volume is locked
      # at the block layer as soon as it exists.
      if [[ $source == /* ]]; then
        device=$source
      else
        device=/dev/$source
        if [ ! -e "$device" ]; then
          lvchange -ay -K --config 'activation/read_only_volume_list=[]' "$source" \
            || die "cannot activate $source"
          lv=$source
          udevadm settle
          log "activated $source"
        fi
      fi
      [ -e "$device" ] || die "$device not found"
      # Also when it was already active: the source is never written.
      if [ -b "$device" ]; then
        blockdev --setro "$device"
      fi

      case $type in
        virtual-machine)
          zvol=$dataset/virtual-machines/$name.block
          # Incus hides zvols of stopped instances.
          zfs set volmode=dev "$zvol"
          udevadm settle
          target=/dev/zvol/$zvol
          [ -b "$target" ] || die "$target did not appear"

          if [ -b "$device" ]; then
            size=$(blockdev --getsize64 "$device")
          else
            size=$(stat -c %s "$device")
          fi
          [ "$size" -le "$(blockdev --getsize64 "$target")" ] \
            || die "source ($size bytes) is larger than the instance's root disk"

          log "copying $device to $target"
          # conv=sparse skips zero blocks, so clear what a previous run left.
          blkdiscard -f "$target"
          dd if="$device" of="$target" bs=4M conv=sparse status=progress
          sync
          cmp -n "$size" "$device" "$target" || die "copy differs from $device"
          log "verified $size bytes"
          ;;
        container)
          workdir=$(mktemp -d /run/yhld-serv1-import-disk.XXXXXX)
          mkdir "$workdir/source" "$workdir/target"
          options=ro
          # Do not replay the journal: the source must stay byte-identical.
          [ "$(blkid -o value -s TYPE "$device")" != ext4 ] || options=ro,noload
          mount -o "$options" "$device" "$workdir/source"
          mount -t zfs "$dataset/containers/$name" "$workdir/target"
          mkdir -p "$workdir/target/rootfs"

          log "copying rootfs of $device"
          rsync -aHAX --numeric-ids --delete --info=progress2 "$workdir/source/" "$workdir/target/rootfs/"

          # Proxmox stores unprivileged rootfs owners shifted on disk; Incus
          # wants them unshifted and maps them itself.
          owner=$(stat -c %u "$workdir/source")
          if [ $# -eq 0 ] && [ "$owner" != 0 ]; then
            set -- "b:0:$owner:65536"
          fi
          if [ $# -gt 0 ]; then
            log "unshifting owners: $*"
            fuidshift "$workdir/target/rootfs" -r "$@"
          fi
          ;;
        *)
          die "unknown instance type $type"
          ;;
      esac
      log "done"
    '';
  };
in {
  options.yhld-serv1.instances = lib.mkOption {
    description = "Incus instances managed by `yhld-serv1-instances`, by name.";
    default = {};
    type = lib.types.attrsOf (lib.types.submodule {
      options = {
        type = lib.mkOption {
          type = lib.types.enum ["container" "virtual-machine"];
          description = "Instance type; fixed at creation.";
        };
        description = lib.mkOption {
          type = lib.types.str;
          default = "";
        };
        profiles = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = ["default"];
        };
        config = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {};
          description = "Instance options; Incus stores every value as a string.";
        };
        devices = lib.mkOption {
          type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
          default = {};
        };
      };
    });
  };

  config.environment.systemPackages = [yhld-serv1-instances yhld-serv1-import-disk];
}
