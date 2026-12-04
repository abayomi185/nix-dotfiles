# yhld-serv1 (YHLD-SERV1)

NixOS on the Supermicro EPYC host, replacing Proxmox VE. It runs the guests
under Incus and serves the NAS shares itself (the `network-share` container is
retired). Hardware, topology and the migration runbook live in
[`homelab`](https://github.com/abayomi185/homelab) under `devices/YHLD-SERV1/`.

Not deployed yet. Installing touches only the WD Blue SN5100; the Kingston
(Proxmox and its guest disks) stays as it is for rollback.

## Modules

| Module | Concern |
| --- | --- |
| `configuration.nix` | boot loader (never writes NVRAM), users, SSH, Nix, CPU tuning |
| `hardware-configuration.nix` | kernel modules, microcode |
| `networking.nix` | `vmbr0` (10.1.5.12, X520 by MAC), `vmbr2` (10.0.7.1), firewall backend |
| `gpu.nix` | RTX 3090 bound to vfio-pci for a later GPU VM; no host GPU driver |
| `check.nix` | `yhld-serv1-check`, a read-only hardware and state report |
| `disko-config.nix` | SN5100: ESP, ext4 root, ZFS pool `yhlp-gues1`; 889G in all, so it fits the Kingston later |
| `storage-base.nix` | Proxmox LVs never activate, ZFS imports only named pools |
| `guest-pool.nix` | imports `yhlp-gues1`, Incus pool on `yhlp-gues1/incus`, ZFS scrub |
| `storage.nix` | data disks by UUID, btrfs scrub, smartd |
| `shares.nix` | NFS, SMB/Time Machine, FTP; addresses 10.1.5.124 and 10.0.7.202 |
| `nas-credentials.nix` | share passwords (sambayom, ftpyom) from nix-secrets |
| `incus.nix` | Incus, UI on `10.1.5.12:8443`, profiles `default` and `vm` |
| `instance-tools.nix` | `yhld-serv1.instances` option, `yhld-serv1-instances`, `yhld-serv1-import-disk` |
| `instances.nix` | the guests moved over from Proxmox |
| `backups.nix` | weekly `incus export` to `/mnt/mocrucial/incus-backups` |

## Build

Everything is x86_64-linux, so it builds on `ml`. `ml` has no KVM: the VM
test runs under emulation there (slow, but it runs).

```sh
build() {
  nix build "$@" --eval-store auto \
    --store ssh-ng://ml@machine-learning.internal.yomitosh.media
}

build .#nixosConfigurations.yhld-serv1.config.system.build.toplevel --no-link
build .#checks.x86_64-linux.yhld-serv1 --no-link -L   # VM test, about 35 min
```

The VM test (`test.nix`) runs the host modules with a test set of guests:
bridge addresses, preseed on a ZFS pool, shares, `yhld-serv1-instances`,
`yhld-serv1-import-disk` for a container and a VM disk, an NFS mount from a
guest, `yhld-serv1-check`, reboots.

## Install

Done while Proxmox runs, from a throwaway VM on `pve` that gets the blank
SN5100 as its only disk (it can't be a PCI passthrough: it shares an IOMMU
group with the `mofp0` drives). Nothing else on the box is touched, and
firmware NVRAM is never written, so Proxmox stays first in the boot order.

On `pve`, as root. The installer is `livecd.iso` (`hosts/livecd`, root SSH
with the shared keys), already in `local:iso`:

```sh
qm create 990 --name yhld-serv1-install --onboot 0 \
  --machine q35 --bios ovmf --cpu host --cores 8 --memory 8192 \
  --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-single \
  --scsi0 /dev/disk/by-id/nvme-WD_Blue_SN5100_2TB_254578801216,serial=SN5100 \
  --ide2 local:iso/livecd.iso,media=cdrom --boot order=ide2
qm start 990
```

Over SSH as root on the VM (`livecd.internal.yomitosh.media`), give the
SN5100 the name `disko-config.nix` uses; the VM sees it as `sda`:

```sh
lsblk -do NAME,SIZE,SERIAL        # sda 1.8T SN5100
mkdir -p /run/udev/rules.d
echo 'KERNEL=="sda", SYMLINK+="disk/by-id/nvme-WD_Blue_SN5100_2TB_254578801216"' \
  > /run/udev/rules.d/99-sn5100.rules
udevadm control --reload && udevadm trigger --settle
```

From the Mac, build on `ml`, fetch the result (the flake needs `nix-secrets`,
so the installer can't evaluate it) and install:

```sh
cfg=.#nixosConfigurations.yhld-serv1.config.system.build
disko=$(build --no-link --print-out-paths $cfg.diskoScript)
system=$(build --no-link --print-out-paths $cfg.toplevel)
nix copy --no-check-sigs \
  --from ssh-ng://ml@machine-learning.internal.yomitosh.media "$disko" "$system"
nix run github:nix-community/nixos-anywhere -- \
  --store-paths "$disko" "$system" --phases disko,install root@livecd.internal.yomitosh.media
```

nixos-anywhere leaves `/mnt` mounted and the pool imported. Export it before
powering off, or the first boot on the box refuses a pool last imported
under the installer's host ID:

```sh
ssh root@livecd.internal.yomitosh.media 'umount -R /mnt && zpool export yhlp-gues1 && poweroff'
```

Don't boot the installed system in the VM: it would take `pve`'s address.

Back on `pve`: `qm set 990 --delete scsi0 && qm destroy 990`.

## Trying it on the hardware

Proxmox and every guest are down for this. Shut down Proxmox, then in the
firmware boot menu (F11) pick the SN5100's `UEFI` entry. The host comes up as
it will after cutover, minus the guests: it mounts the data disks, serves the
shares and takes CT 202's addresses. The Proxmox LVs stay inactive.

```sh
ssh yom@10.1.5.12        # same address as pve: expect a host key warning
sudo yhld-serv1-check
```

A plain reboot goes back to Proxmox. The firmware adds a `UEFI OS` entry for
the SN5100's ESP by itself once it has booted from it; `yhld-serv1-check`
shows which entry is which by partition GUID. At cutover, put it first:

```sh
efibootmgr -o <SN5100 entry>,<Kingston entry>,…
```

## Instances

Incus preseed cannot declare instances, so they are applied by hand from
`instances.nix`:

```sh
yhld-serv1-instances diff              # declared vs live
yhld-serv1-instances apply knode3      # create if missing, else update
yhld-serv1-import-disk pve/vm-703-disk-1 knode3   # copy the Proxmox disk in
incus start knode3
```

`yhld-serv1-import-disk` copies with `dd`, checks with `cmp`, and refuses an
instance that has already run under Incus unless given `--force`.

`apply` replaces an instance's config and devices with what is declared and
keeps the keys Incus manages (`volatile.*`, `image.*`). It never deletes an
instance.

## Set by hand after install

- `passwd yom` for console and IPMI logins. SSH is key-only.
- Trust a browser or remote client for the web UI and API: open
  `https://10.1.5.12:8443` and follow its steps (`incus config trust add`).
