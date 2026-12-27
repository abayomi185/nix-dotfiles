# Agent host

NixOS VM on [yhld-serv1](../yhld-serv1/README.md) that runs coding agents. The
agent server is T3 Code, reached through T3 Connect, so no port is open besides
SSH.

## Access

Agents run as `yomi`, which holds GitHub credentials only: no SOPS key, and no
SSH key for the homelab hosts. The user has no sudo, and Docker is rootless.
Administer it as `root` over SSH.

The NAS trusts its NFS clients by address. Incus on yhld-serv1 drops traffic from
any address but this VM's own, and all IPv6, so not even root here can pose as
one of them.

The VM is on the infra VLAN, which can reach every other VLAN. Agents can use any
LAN service that has no login or a default one.

## Install

Build a disk image with the system installed, on yhld-serv1:

```sh
nix build --no-link --print-out-paths --eval-store auto \
  --store ssh-ng://root@yhld-serv1.internal.yomitosh.media \
  .#nixosConfigurations.agent-host.config.system.build.diskoImages
```

Then, as root on yhld-serv1, with `agent-host` in its deployed `instances.nix`:

```sh
yhld-serv1-instances apply agent-host
yhld-serv1-import-disk <image path>/main.raw agent-host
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

Update T3 Code with `t3 update`. Claude Code and Codex come from
nixpkgs-unstable and update with the flake.

## Deploy

```sh
nix shell nixpkgs#nixos-rebuild -c nixos-rebuild switch --flake .#agent-host \
  --target-host root@agent-host.internal.yomitosh.media \
  --build-host root@yhld-serv1.internal.yomitosh.media
```
