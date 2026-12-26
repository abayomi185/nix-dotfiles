# Agent host

NixOS VM on [yhld-serv1](../yhld-serv1/README.md) that runs coding agents. The
agent server is T3 Code, reached through T3 Connect, so no port is open besides
SSH.

## Access

Agents run as `yomi`, which holds GitHub credentials only: no SOPS key, and no
SSH key for the homelab hosts. The user has no sudo, and Docker is rootless.
Keep it that way: the NAS exports NFS to this subnet with `no_root_squash`, so
root on this VM can write to the NAS as root. Administer it as `root` over SSH.

The VM is on the infra VLAN, so agents can still reach LAN services that need no
login.

## Install

On yhld-serv1, deployed with `agent-host` in its `instances.nix` and with a
NixOS installer ISO at `/root/nixos-minimal.iso`:

```sh
yhld-serv1-instances apply agent-host
incus config device add agent-host installer disk source=/root/nixos-minimal.iso boot.priority=10
incus start agent-host
```

In the VM's console in the Incus UI (`https://10.1.5.12:8443`), set root's
password with `sudo passwd` and read `<ISO_IP>` from `ip a`.

From the Mac, build on yhld-serv1:

```sh
nix build --no-link --print-out-paths --eval-store auto \
  --store ssh-ng://root@yhld-serv1.internal.yomitosh.media \
  .#nixosConfigurations.agent-host.config.system.build.{diskoScript,toplevel}
```

As root on yhld-serv1, install the two printed paths (it asks for the installer's
root password):

```sh
nix run github:nix-community/nixos-anywhere -- \
  --store-paths <disko-script> <nixos-system> root@<ISO_IP>
incus stop -f agent-host   # it rebooted into the installer
incus config device remove agent-host installer
incus start agent-host
```

## Set up the agents

As `yomi` on the VM:

```sh
gh auth login   # HTTPS
claude auth login
codex login
curl -fsSL https://t3.codes/install.sh | T3CODE_CHANNEL=nightly sh
t3 up --connect
```

Then, as root, `systemctl restart home-manager-yomi` installs the agent skills,
some of which are in a private repo.

T3 Code updates itself (`t3 update`). Claude Code and Codex come from
nixpkgs-unstable and update with the flake.

## Deploy

```sh
nix shell nixpkgs#nixos-rebuild -c nixos-rebuild switch --flake .#agent-host \
  --target-host root@agent-host.internal.yomitosh.media \
  --build-host root@yhld-serv1.internal.yomitosh.media
```
