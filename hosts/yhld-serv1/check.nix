# `yhld-serv1-check`: read-only report on the hardware and on what the host
# holds. Exits 1 if a guest disk on the Kingston is active or a pool other
# than `yhlp-gues1` is imported; every WARN is a finding to look at.
{
  config,
  pkgs,
  ...
}: let
  # The VM test matches the uplink by name instead.
  uplinkMac = config.systemd.network.networks."10-uplink".matchConfig.PermanentMACAddress or "none";
  # sonamesh gets this USB controller as a `pci` device.
  passthroughController = "0000:02:00.3";

  yhld-serv1-check = pkgs.writeShellApplication {
    name = "yhld-serv1-check";
    runtimeInputs = [
      config.boot.zfs.package
      pkgs.efibootmgr
      pkgs.findutils
      pkgs.gnused
      pkgs.iproute2
      pkgs.util-linux
    ];
    text = ''
      if [ "$(id -u)" != 0 ]; then
        echo "yhld-serv1-check: must run as root" >&2
        exit 2
      fi

      failures=0
      section() {
        printf '\n== %s ==\n' "$1"
      }
      ok() {
        echo "  ok    $*"
      }
      warn() {
        echo "  WARN  $*"
      }
      fail() {
        echo "  FAIL  $*"
        failures=$((failures + 1))
      }
      indent() {
        sed 's/^/    /'
      }

      section "Network"
      uplink=""
      for dev in /sys/class/net/*; do
        [ -e "$dev/device" ] || continue
        name=''${dev##*/}
        mac=$(cat "$dev/address")
        carrier=$(cat "$dev/carrier" 2>/dev/null || echo 0)
        speed=$(cat "$dev/speed" 2>/dev/null || echo "?")
        master=none
        if [ -e "$dev/master" ]; then
          master=$(basename "$(readlink "$dev/master")")
        fi
        echo "    $name $mac carrier=$carrier speed=$speed master=$master"
        if [ "$mac" = "${uplinkMac}" ]; then
          uplink=$name
          if [ "$carrier" = 1 ] && [ "$master" = vmbr0 ]; then
            ok "uplink $name: link up at $speed Mb/s, port of vmbr0"
          else
            warn "uplink $name: carrier=$carrier master=$master"
          fi
        fi
      done
      [ -n "$uplink" ] || warn "uplink NIC ${uplinkMac} not found"
      ip -brief address show type bridge | indent
      echo "    (vmbr2 has no ports of its own: DOWN until a guest attaches)"

      section "Virtualisation"
      if [ -e /dev/kvm ]; then
        ok "/dev/kvm"
      else
        warn "/dev/kvm missing (SVM off in firmware?)"
      fi
      groups=$(find /sys/kernel/iommu_groups -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)
      if [ "$groups" -gt 0 ]; then
        ok "IOMMU on, $groups groups"
        # Passed-through devices must not share a group with anything else.
        for address in ${passthroughController} 0000:81:00.0; do
          group=/sys/bus/pci/devices/$address/iommu_group
          if [ -e "$group" ]; then
            echo "    $address: group $(basename "$(readlink "$group")") with $(find "$group/devices" -mindepth 1 -printf '%f ')"
          else
            warn "PCI device $address not found"
          fi
        done
      else
        warn "no IOMMU groups (IOMMU off in firmware?)"
      fi

      section "GPU"
      # Held by vfio-pci for a later passthrough (gpu.nix).
      for address in 0000:81:00.0 0000:81:00.1; do
        driver=$(basename "$(readlink "/sys/bus/pci/devices/$address/driver" 2>/dev/null)" 2>/dev/null || true)
        if [ "$driver" = vfio-pci ]; then
          ok "$address on vfio-pci"
        else
          warn "$address on ''${driver:-no driver}, expected vfio-pci"
        fi
      done

      section "ZFS"
      if [ -e /sys/module/zfs/version ]; then
        ok "module $(cat /sys/module/zfs/version)"
      else
        warn "module not loaded"
      fi
      for pool in $(zpool list -H -o name 2>/dev/null || true); do
        if [ "$pool" = yhlp-gues1 ]; then
          zpool status -x yhlp-gues1 | indent
        else
          fail "unexpected pool imported: $pool"
        fi
      done
      zpool list -H -o name yhlp-gues1 >/dev/null 2>&1 || warn "pool yhlp-gues1 not imported"

      section "Disks"
      lsblk -o NAME,TRAN,RO,SIZE,MODEL,FSTYPE,MOUNTPOINTS | indent
      for mount in /mnt/mofp0 /mnt/mospeed /mnt/mopower /mnt/mocrucial; do
        if findmnt -rn "$mount" >/dev/null; then
          ok "$mount mounted"
        else
          warn "$mount not mounted"
        fi
      done

      section "Kingston (Proxmox)"
      # No LV in VG pve may be active (storage-base.nix); yhld-serv1-import-disk
      # activates one at a time and deactivates it again.
      active=$(find /sys/class/block -maxdepth 1 -name 'dm-*' -printf '%f\n')
      if [ -n "$active" ]; then
        fail "active device-mapper devices (Proxmox LVs?): $(echo "$active" | tr '\n' ' ')"
      else
        ok "no device-mapper devices: no Proxmox LV is active"
      fi

      section "Firmware boot entries"
      # Disk entries only, cut to the ESP's partition GUID: the SN5100's and
      # the Kingston's both read `UEFI OS`.
      if [ -d /sys/firmware/efi/efivars ]; then
        entries=$(efibootmgr) || warn "efibootmgr failed"
        grep -E '^Boot(Current|Order)|HD\(' <<<"$entries" \
          | sed -E 's/(HD\([0-9]+,GPT,[0-9a-f-]+).*/\1)/' | indent || true
        lsblk -no PARTUUID,PATH /dev/disk/by-partlabel/disk-main-esp 2>/dev/null \
          | sed 's/^/    this ESP: /' || true
      else
        warn "not booted through UEFI"
      fi

      echo
      if [ "$failures" -gt 0 ]; then
        echo "$failures check(s) FAILED."
        exit 1
      fi
      echo "No failures. Each WARN is a finding to look at."
    '';
  };
in {
  environment.systemPackages = [yhld-serv1-check];
}
