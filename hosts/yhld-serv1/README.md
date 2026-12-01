# yhld-serv1 (YHLD-SERV1)

NixOS on the Supermicro EPYC host, replacing Proxmox VE. It runs the guests
under Incus and serves the NAS shares itself (the `network-share` container is
retired). Hardware, topology and the migration runbook live in
[`homelab`](https://github.com/abayomi185/homelab) under `devices/YHLD-SERV1/`.

Not deployed yet. Installing touches only the WD Blue SN5100; the Kingston
(Proxmox and its guest disks) stays as it is for rollback.

## Modules

`base.nix` is everything that is safe to boot on the box without touching its
disks. The USB trial stick imports it too.

| Module | Concern |
| --- | --- |
| `configuration.nix` | boot loader, users, SSH, Nix, CPU tuning |
| `hardware-configuration.nix` | kernel modules, microcode |
| `networking.nix` | `vmbr0` (10.1.5.12, X520 by MAC), `vmbr2` (10.0.7.1), firewall backend |
| `storage-base.nix` | LVM never auto-activates, ZFS imports only named pools |
| `gpu.nix` | RTX 3090 bound to vfio-pci for knode6; no host GPU driver |
| `incus.nix` | Incus, UI on `10.1.5.12:8443`, profiles `default` and `vm` |
| `instance-tools.nix` | `yhld-serv1.instances` option, `yhld-serv1-instances`, `yhld-serv1-import-disk` |

`trial.nix` is only on the stick: the read-only lock on internal disks,
`yhld-serv1-trial-check` and `yhld-serv1-trial-install`.

Added by `default.nix` for the installed system:

| Module | Concern |
| --- | --- |
| `disko-config.nix` | SN5100: ESP, ext4 root, ZFS pool `ssd`; 889G in all, so it fits the Kingston later |
| `guest-pool.nix` | imports `ssd`, Incus pool on `ssd/incus`, ZFS scrub |
| `storage.nix` | data disks by UUID, btrfs scrub, smartd |
| `shares.nix` | NFS, SMB/Time Machine, FTP; addresses 10.1.5.124 and 10.0.7.202 |
| `instances.nix` | the guests moved over from Proxmox |
| `backups.nix` | weekly `incus export` to `/mnt/mocrucial/incus-backups` |

The boot menu has a second entry, `trial` (`specialisation.trial`): base,
disk layout and guest pool only. No data disk is mounted, nothing is shared
and CT 202's addresses are not taken. Incus starts on the first `incus`
command and then starts any guest set to autostart.

## Build

Everything is x86_64-linux, so it builds on `ml`. `ml` has no KVM: the VM
test and the disk image run under emulation there (slow, but they run).

```sh
build() {
  nix build "$@" --eval-store auto \
    --store ssh-ng://ml@machine-learning.internal.yomitosh.media
}

build .#nixosConfigurations.yhld-serv1.config.system.build.toplevel --no-link
build .#checks.x86_64-linux.yhld-serv1 --no-link -L   # VM test, about 35 min
```

The VM test (`test.nix`) boots two machines. `yhld-serv1` runs the installed
modules with a test set of guests: bridge addresses, preseed on a ZFS pool,
shares, `yhld-serv1-instances`, `yhld-serv1-import-disk` for a container and a VM
disk, an NFS mount from a guest, reboots. `trial` runs the stick modules
with NVMe, SCSI and USB disks: the read-only lock, `yhld-serv1-trial-check` and
what `yhld-serv1-trial-install` refuses.

## USB trial stick

`yhld-serv1-usb` (`usb.nix`) is `base.nix` plus `trial.nix` as a disk image. It
boots the real hardware with every internal disk locked read-only, so it can
be tried while Proxmox stays installed, and it carries the `yhld-serv1` system to
install onto the SN5100 without network.

Build the image on `ml` and fetch it:

```sh
build .#packages.x86_64-linux.yhld-serv1-usb-image --no-link --print-out-paths
nix copy --no-check-sigs \
  --from ssh-ng://ml@machine-learning.internal.yomitosh.media <out path>
```

Write `<out path>/yhld-serv1-usb.img` to a stick of 32 GB or more. Check the
device twice: `dd` overwrites whatever it is pointed at.

```sh
# macOS
diskutil list external physical
diskutil unmountDisk /dev/diskN
sudo dd if=<out path>/yhld-serv1-usb.img of=/dev/rdiskN bs=4m && sync

# Linux
sudo dd if=<out path>/yhld-serv1-usb.img of=/dev/disk/by-id/usb-<stick> \
  bs=4M oflag=direct status=progress
```

Boot it:

1. Shut down every guest and then Proxmox. The stick takes the uplink and
   the bridge MAC; `pve` must stay off for the whole trial.
2. Plug the stick into a port that is not on the sonamesh USB controller
   (`0000:02:00.3`).
3. In the firmware boot menu (F11) pick the `UEFI:` entry for the stick, not
   the legacy one.
4. The console logs in as root. The host is `yhld-serv1-usb` on a DHCP lease:
   `ssh root@yhld-serv1-usb.internal.yomitosh.media`.

On the stick:

```sh
yhld-serv1-trial-check     # read-only report; exits 1 if a disk is not safe
yhld-serv1-trial-install   # asks for `yes`; writes to the SN5100 and nothing else
```

Data disks can be looked at through read-only mounts: `-o ro,noload` for
ext4, `-o ro,rescue=nologreplay` for btrfs.

`yhld-serv1-trial-install` refuses unless
`nvme-WD_Blue_SN5100_2TB_254578801216` is present and either blank or laid
out by an earlier run (then only with `--reinstall`, since after cutover
that disk holds every guest). It registers "Linux Boot Manager" first in the
firmware boot order. After it, boot the `trial` entry once from the SN5100,
then put the Proxmox entry back first (`efibootmgr -o`, or the firmware
setup) before ending the trial, or Proxmox will not come back by itself.

## Instances

Incus preseed cannot declare instances, so they are applied by hand from
`instances.nix`:

```sh
yhld-serv1-instances diff              # declared vs live
yhld-serv1-instances apply knode3      # create if missing, else update
yhld-serv1-import-disk pve/vm-703-disk-1 knode3   # copy the Proxmox disk in
incus start knode3
```

knode6 is new rather than imported: create it, boot a NixOS installer ISO
in it, then install `.#knode6` over SSH with nixos-anywhere
(`hosts/knode/README.md`):

```sh
yhld-serv1-instances apply knode6
incus config device add knode6 installer disk source=/root/nixos-minimal.iso boot.priority=10
incus start knode6 --console
# after nixos-anywhere: incus config device remove knode6 installer
```

`yhld-serv1-import-disk` copies with `dd`, checks with `cmp`, and refuses an
instance that has already run under Incus unless given `--force`.

`apply` replaces an instance's config and devices with what is declared and
keeps the keys Incus manages (`volatile.*`, `image.*`). It never deletes an
instance.

## Set by hand after install

- `passwd yom` for console and IPMI logins. SSH is key-only.
- `smbpasswd -a sambayom` and `passwd ftpyom` for the shares.
- Trust a browser or remote client for the web UI and API: open
  `https://10.1.5.12:8443` and follow its steps (`incus config trust add`).
