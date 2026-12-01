# USB trial stick: boots YHLD-SERV1 with every internal disk locked
# read-only, reports on the hardware and can install the real system onto
# the SN5100. Added to ./base.nix by ./usb.nix.
#
#   yhld-serv1-trial-check     read-only report; fails if a disk is not safe
#   yhld-serv1-trial-install   installs `yhld-serv1` onto the SN5100, nothing else
{
  config,
  lib,
  outputs,
  pkgs,
  ...
}: let
  # The system the stick installs; its whole closure is on the stick.
  installed = outputs.nixosConfigurations.yhld-serv1.config;
  installedSystem = installed.system.build.toplevel;

  # The only disk the installer may write to.
  target = "nvme-WD_Blue_SN5100_2TB_254578801216";
  # GPT names disko gives the partitions; how a re-run recognises its own disk.
  targetPartLabels = lib.sort lib.lessThan (lib.mapAttrsToList (_: partition: partition.label) installed.disko.devices.disk.main.content.partitions);
  unlockFlag = "/run/yhld-serv1-trial-install";

  uplinkMac = config.systemd.network.networks."10-uplink".matchConfig.PermanentMACAddress;
  # sonamesh gets this USB controller as a `pci` device.
  passthroughController = "0000:02:00.3";

  yhld-serv1-trial-check = pkgs.writeShellApplication {
    name = "yhld-serv1-trial-check";
    runtimeInputs = [
      config.boot.zfs.package
      pkgs.efibootmgr
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gnused
      pkgs.iproute2
      pkgs.lvm2
      pkgs.util-linux
    ];
    text = ''
      if [ "$(id -u)" != 0 ]; then
        echo "yhld-serv1-trial-check: must run as root" >&2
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
      # Held by vfio-pci for knode6 (gpu.nix).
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
      imported=$(zpool list -H -o name 2>/dev/null || true)
      if [ -z "$imported" ]; then
        ok "no pool imported"
      else
        fail "imported pools: $imported"
      fi
      echo "    pools found on disk (scan only):"
      zpool import 2>&1 | indent || true

      section "Disks"
      lsblk -o NAME,TRAN,RO,SIZE,MODEL,SERIAL,FSTYPE,MOUNTPOINTS | indent
      target=""
      if [ -b /dev/disk/by-id/${target} ]; then
        target=$(readlink -f /dev/disk/by-id/${target})
        ok "install target ${target} is $target"
      else
        warn "install target ${target} not found"
      fi
      locked=0
      for dev in /sys/class/block/nvme* /sys/class/block/sd*; do
        [ -e "$dev" ] || continue
        node=/dev/''${dev##*/}
        case $(readlink -f "$dev") in
          */usb[0-9]*/*) continue ;;
        esac
        if [ "$(cat "$dev/ro")" = 1 ]; then
          locked=$((locked + 1))
        elif [ -e ${unlockFlag} ] && [ -n "$target" ] && [ "''${node#"$target"}" != "$node" ]; then
          warn "$node is writable (unlocked by yhld-serv1-trial-install)"
        else
          fail "$node is writable"
        fi
        if [ -n "$(findmnt -rn -o TARGET -S "$node" || true)" ]; then
          fail "$node is mounted"
        fi
      done
      ok "$locked internal disks and partitions are read-only"
      if [ -n "$(swapon --noheadings --show=NAME)" ]; then
        fail "swap is active"
      fi

      section "Device mapper"
      if [ -n "$(find /sys/class/block -maxdepth 1 -name 'dm-*')" ]; then
        fail "active device-mapper devices (LVM volumes?):"
        dmsetup ls | indent
      else
        ok "no device-mapper devices: no LVM volume is active"
      fi

      section "Firmware boot entries"
      if [ -d /sys/firmware/efi/efivars ]; then
        efibootmgr | indent || warn "efibootmgr failed"
      else
        warn "not booted through UEFI: yhld-serv1-trial-install will refuse"
      fi

      section "Boot stick"
      root=$(findmnt -no SOURCE /)
      disk=$(lsblk -no PKNAME "$root" | head -n 1)
      path=$(readlink -f "/sys/class/block/''${disk:-''${root##*/}}")
      controller=$(grep -oE '[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f]' <<<"$path" | tail -n 1 || true)
      case $path in
        */usb[0-9]*/*)
          if [ "$controller" = ${passthroughController} ]; then
            warn "stick is on USB controller $controller, the one sonamesh gets: use another port before testing its passthrough"
          else
            ok "stick on USB controller $controller"
          fi
          ;;
        *)
          warn "root ($root) is not on USB"
          ;;
      esac

      echo
      if [ "$failures" -gt 0 ]; then
        echo "$failures check(s) FAILED: the internal disks are not safe."
        exit 1
      fi
      echo "No failures. Each WARN is a hardware finding to look at."
    '';
  };

  yhld-serv1-trial-install = pkgs.writeShellApplication {
    name = "yhld-serv1-trial-install";
    runtimeInputs = [
      config.boot.zfs.package
      pkgs.gnused
      pkgs.nixos-enter
      pkgs.nixos-install
      pkgs.util-linux
    ];
    text = ''
      die() {
        echo "yhld-serv1-trial-install: $*" >&2
        exit 1
      }
      [ "$(id -u)" = 0 ] || die "must run as root"
      reinstall=false
      [ "''${1:-}" != --reinstall ] || reinstall=true

      target=/dev/disk/by-id/${target}
      [ -b "$target" ] || die "$target not found; there is no other disk to install to"
      device=$(readlink -f "$target")

      # Blank, or laid out by an earlier run. Anything else is someone's data.
      signatures=$(wipefs --noheadings --output TYPE "$device")
      labels=$(lsblk -nro PARTLABEL "$device" | sed '/^$/d' | sort | tr '\n' ' ')
      if [ -z "$signatures" ]; then
        echo "$device is blank"
      elif [ "$labels" = "${lib.concatMapStrings (label: "${label} ") targetPartLabels}" ]; then
        # After cutover that install holds every migrated guest.
        $reinstall || die "$device holds an earlier yhld-serv1 install, possibly with guests; pass --reinstall to wipe it"
        echo "$device holds an earlier yhld-serv1 install; it will be wiped"
      else
        lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL "$device" >&2
        die "$device is neither blank nor an earlier yhld-serv1 install"
      fi

      [ -d /sys/firmware/efi/efivars ] \
        || die "not booted through UEFI; the installed system could not register its boot entry"

      # Lift the lock for this disk only; the udev rule honours the flag.
      touch ${unlockFlag}
      for node in "$device" "$device"p*; do
        if [ -b "$node" ]; then
          blockdev --setrw "$node"
        fi
      done

      # Asks for a typed `yes`, then partitions, formats and mounts on /mnt.
      ${installed.system.build.destroyFormatMount}/bin/disko-destroy-format-mount
      nixos-install --system ${installedSystem} --no-root-password --no-channel-copy --substituters ""

      # SSH is key-only; without this there is no console or IPMI login.
      if [ -t 0 ]; then
        nixos-enter --root /mnt -c 'passwd yom' || echo "password not set; run passwd yom after the first boot" >&2
      fi

      # The pool stays imported, not exported: the installed system shares
      # this hostid and imports it, while Proxmox (zfs-import-scan) refuses a
      # pool last used by another host.
      umount -R /mnt
      echo "Installed. Reboot and pick the trial entry of 'Linux Boot Manager'."
    '';
  };
in {
  assertions = [
    {
      assertion = lib.catAttrs "device" (lib.attrValues installed.disko.devices.disk) == ["/dev/disk/by-id/${target}"];
      message = "yhld-serv1-trial-install only unlocks ${target}; the disko layout of yhld-serv1 must use that disk and no other.";
    }
  ];

  # Tells the stick apart from the installed system at the prompt.
  networking.hostName = lib.mkForce "yhld-serv1-usb";

  # ── Internal disks stay untouched ───────────────────────────────────────
  # Every disk and partition that is not on USB is set read-only at the block
  # layer as soon as it appears: opening one for writing fails in the kernel,
  # so mkfs, zpool create, LVM activation and read-write mounts cannot
  # happen, whatever is typed. Read-only mounts by hand still work
  # (`-o ro,noload` for ext4, `-o ro,rescue=nologreplay` for btrfs).
  # NOTE: matching on a USB ancestor rather than ID_BUS, which is only set
  # once the persistent-storage rules have run.
  services.udev.extraRules = ''
    SUBSYSTEM=="block", SUBSYSTEMS=="usb", ENV{SERV1_TRIAL_WRITABLE}="1"
    SUBSYSTEM=="block", ENV{ID_SERIAL}=="${lib.removePrefix "nvme-" target}", TEST=="${unlockFlag}", ENV{SERV1_TRIAL_WRITABLE}="1"
    SUBSYSTEM=="block", ACTION!="remove", KERNEL=="nvme*|sd*", ENV{SERV1_TRIAL_WRITABLE}!="1", RUN+="${pkgs.util-linux}/bin/blockdev --setro $devnode"
  '';
  # Nothing internal is mounted, swapped on or imported: the image brings its
  # own root and ESP, storage-base.nix keeps LVM and ZFS off the disks.

  # Tools to look at mofp0 by hand; nothing is mounted by itself.
  boot.supportedFilesystems = ["btrfs"];

  # USB-attached SCSI sticks and enclosures.
  boot.initrd.availableKernelModules = ["uas"];

  # ── Network ─────────────────────────────────────────────────────────────
  # A lease instead of the static address: Proxmox must be powered off for
  # the trial anyway, but the stick should not claim 10.1.5.12 by itself.
  systemd.network.networks."20-vmbr0" = {
    address = lib.mkForce [];
    gateway = lib.mkForce [];
    networkConfig.DHCP = "ipv4";
  };

  # ── Incus ───────────────────────────────────────────────────────────────
  # Starts on the first `incus` command. Throwaway guests live on the stick.
  virtualisation.incus = {
    socketActivation = true;
    preseed = {
      config."core.https_address" = lib.mkForce ":8443";
      storage_pools = [
        {
          name = "default";
          driver = "dir";
        }
      ];
    };
  };

  # ── Console ─────────────────────────────────────────────────────────────
  # Logins are key-only, and the network is one of the things on trial.
  services.getty.autologinUser = "root";

  # ── Install ─────────────────────────────────────────────────────────────
  # The trial runs with Proxmox off, and with it the only x86_64 builder; not
  # all of the system is on cache.nixos.org. So the stick carries the
  # installed system and installs it without network.
  system.extraDependencies = [installedSystem];

  environment.systemPackages = [
    yhld-serv1-trial-check
    yhld-serv1-trial-install
  ];
}
