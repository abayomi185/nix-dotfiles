# serv1 (YHLD-SERV1)

NixOS on the Supermicro EPYC host, replacing Proxmox VE. It runs the guests
under Incus and serves the NAS shares itself (the `network-share` container is
retired). Hardware, topology and the migration runbook live in
[`homelab`](https://github.com/abayomi185/homelab) under `devices/YHLD-SERV1/`.

Not deployed yet. Installing touches only the WD Blue SN5100; the Kingston
(Proxmox and its guest disks) stays as it is for rollback.

## Modules

`base.nix` is everything that is safe to boot on the box without touching its
disks. The USB trial image imports it too.

| Module | Concern |
| --- | --- |
| `configuration.nix` | boot loader, users, SSH, Nix, CPU tuning |
| `hardware-configuration.nix` | kernel modules, microcode |
| `networking.nix` | `vmbr0` (10.1.5.12, X520 by MAC), `vmbr2` (10.0.7.1), firewall backend |
| `storage-base.nix` | LVM never auto-activates, ZFS imports only named pools |
| `gpu.nix` | NVIDIA 595.71.05 open driver, persistenced, 100 W cap |
| `incus.nix` | Incus, UI on `10.1.5.12:8443`, profiles `default` and `vm` |
| `instance-tools.nix` | `serv1.instances` option, `serv1-instances`, `serv1-import-disk` |

Added by `default.nix` for the installed system:

| Module | Concern |
| --- | --- |
| `disko-config.nix` | SN5100: ESP, ext4 root, ZFS pool `ssd` |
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

```sh
nix eval .#nixosConfigurations.serv1.config.system.build.toplevel.drvPath
nix build .#nixosConfigurations.serv1.config.system.build.toplevel \
  --builders 'ssh-ng://ml@machine-learning.internal.yomitosh.media x86_64-linux'
```

## Instances

Incus preseed cannot declare instances, so they are applied by hand from
`instances.nix`:

```sh
serv1-instances diff              # declared vs live
serv1-instances apply knode3      # create if missing, else update
serv1-import-disk pve/vm-703-disk-1 knode3   # copy the Proxmox disk in
incus start knode3
```

`apply` replaces an instance's config and devices with what is declared and
keeps the keys Incus manages (`volatile.*`, `image.*`). It never deletes an
instance.

## Set by hand after install

- `passwd yom` for console and IPMI logins. SSH is key-only.
- `smbpasswd -a sambayom` and `passwd ftpyom` for the shares.
- Trust a browser or remote client for the web UI and API: open
  `https://10.1.5.12:8443` and follow its steps (`incus config trust add`).
