# yhld-serv1 (YHLD-SERV1)

NixOS on the Supermicro EPYC host, replacing Proxmox VE. It runs the guests
under Incus and serves the NAS shares itself (the `network-share` container is
retired). Hardware, topology and the migration runbook live in
[`homelab`](https://github.com/abayomi185/homelab) under `devices/YHLD-SERV1/`.

Live since 2026-12-04, booting from the Kingston NVMe.

## Modules

| Module | Concern |
| --- | --- |
| `configuration.nix` | boot loader (never writes NVRAM), users, SSH, Nix, CPU tuning |
| `hardware-configuration.nix` | kernel modules, microcode |
| `networking.nix` | `vmbr0` (10.1.5.12, X520 by MAC), `vmbr2` (10.0.7.1), firewall backend |
| `gpu.nix` | RTX 3090 bound to vfio-pci for a later GPU VM; no host GPU driver |
| `check.nix` | `yhld-serv1-check`, a read-only hardware and state report |
| `disko-config.nix` | Kingston: ESP, ext4 root |
| `storage-base.nix` | ZFS imports only named pools, ARC cap |
| `guest-pool.nix` | Incus pool `fast1` on `yhlp-fast1/incus`, ZFS scrub |
| `storage.nix` | NVMe pool `yhlp-fast1` (k8s app data, guests) with hourly copies of the k8s data on the HDD pool, HDD pool `yhlp-bulk1` (JBOD: NAS data, media, games, Time Machine, backups) and its daily snapshots, smartd |
| `shares.nix` | NFS, SMB/Time Machine, FTP; addresses 10.1.5.124 and 10.0.7.202; SMB deletes (except Time Machine) stay in `.recycle` for 120 days |
| `nas-credentials.nix` | share passwords (sambayom, ftpyom) from nix-secrets |
| `incus.nix` | Incus, UI on `10.1.5.12:8443`, profiles `default` and `vm` |
| `instance-tools.nix` | `yhld-serv1.instances` option, `yhld-serv1-instances`, `yhld-serv1-import-disk` |
| `instances.nix` | the guests |
| `backups.nix` | weekly `incus export` to `/mnt/yhlp-bulk1/backups/incus` |

## Build and deploy

There is no other x86_64 builder, so builds run on the host itself (it has
KVM, so the VM test is quick there):

```sh
nix shell nixpkgs#nixos-rebuild -c nixos-rebuild switch --flake .#yhld-serv1 \
  --target-host root@yhld-serv1.internal.yomitosh.media \
  --build-host root@yhld-serv1.internal.yomitosh.media
```

It is also the Mac's remote builder, aarch64-linux emulated (at idle
priority, behind the guests):

```sh
nix build .#nixosConfigurations.travel-router.config.system.build.sdImage \
  --builders 'ssh-ng://root@yhld-serv1.internal.yomitosh.media x86_64-linux,aarch64-linux'
```

The VM test (`test.nix`, `.#checks.x86_64-linux.yhld-serv1`) runs the host
modules with a test set of guests: bridge addresses, preseed on a ZFS pool,
shares, the SMB recycle bin, `yhld-serv1-instances`, `yhld-serv1-import-disk`
for a container and a VM disk, an NFS mount from a guest, `yhld-serv1-check`,
reboots.
`nas-credentials.nix` is left out of it (no secrets in the test).

## Reinstall

Install from the Mac with nixos-anywhere (`diskoScript` + `toplevel`). On a
running host it kexecs into its own RAM installer, so no ISO is needed; the
BMC's HTML5 console has no virtual media. To run something offline by hand
(e.g. a disk copy), kexec the same way: unpack nixos-images'
`nixos-kexec-installer-x86_64-linux.tar.gz`, `incus stop --all`, then run
`kexec/run` with its last line swapped for `systemctl kexec` (a clean
shutdown). The installer takes a DHCP address and the host's SSH keys.
Before the first boot:

- Restore the old host SSH key (`--extra-files` with
  `etc/ssh/ssh_host_ed25519_key{,.pub}`), or add the new key's age recipient
  to nix-secrets and `sops updatekeys`. Otherwise the share passwords can't be
  decrypted and `nas-passwords.service` fails.

The guests survive on `yhlp-fast1/incus`, but the new Incus doesn't know them,
and its preseed fails because that dataset isn't empty. After the first boot:

```sh
incus profile create vm   # guests refer to it; the preseed fills it in
incus admin recover       # pool `fast1`, driver `zfs`, source `yhlp-fast1/incus`
systemctl restart incus-preseed
yhld-serv1-instances apply && incus start --all
```

Firmware NVRAM is never written: put the new disk's `UEFI OS` entry first with
`efibootmgr -o` (`yhld-serv1-check` shows which entry is which).

## JBOD powered on after the host

The host boots without the JBOD: the k8s app data is served, its own
exports, SMB and FTP stay down. Once its drives are up:

```sh
systemctl start samba-smbd vsftpd /mnt/yhlp-bulk1/backups
exportfs -f
```

## Instances

Incus preseed cannot declare instances, so they are applied by hand from
`instances.nix`:

```sh
yhld-serv1-instances diff              # declared vs live
yhld-serv1-instances apply knode3      # create if missing, else update
yhld-serv1-import-disk <source> knode3   # copy a disk in
incus start knode3
```

`<source>` is a raw image file or a block device. `yhld-serv1-import-disk`
copies with `dd`, checks with `cmp`, never writes to the source, and refuses an
instance that has already run under Incus unless given `--force`.

`apply` replaces an instance's config and devices with what is declared and
keeps the keys Incus manages (`volatile.*`, `image.*`). It never deletes an
instance.

## Set by hand after a reinstall

- `passwd yom` for console and IPMI logins. SSH is key-only.
- Trust a browser or remote client for the web UI and API: open
  `https://10.1.5.12:8443` and follow its steps (`incus config trust add`).
