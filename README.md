# ❄️ Yomi’s Nix dotfiles

I use [Nix](flake.nix) to configure my Macs and run my homelab.

## Take a look around

- **On my desk** · [MacBook Pro](hosts/mbp14/) and [Mac Studio](hosts/mstdo/) run nix-darwin. [Home Manager](modules/home-manager/) ties the two together.
- **In the rack** · NixOS runs the [firewall](hosts/firewall/), [Home Assistant](hosts/home-assistant/) and [k3s nodes](hosts/knode/). Even the [UniFi network](infra/unifi/default.nix) lives here.
- **In my terminal** · Follow [my MacBook setup](hosts/mbp14/home.nix) into [Zsh](modules/home-manager/shell/zsh.nix), [Starship](modules/home-manager/shell/starship.nix) and [Neovim](modules/home-manager/apps/neovim-unstable.nix).

[Rebuild a Linux host from macOS](docs/remote-nixos-rebuilds.md) · [See what runs on the cluster →](https://github.com/abayomi185/home-ops)
