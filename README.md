# ❄️ Yomi's nix-dotfiles

My [flake](flake.nix) for keeping a couple of Macs and a small NixOS homelab mostly in sync.

## 🗂️ Layout

- [`hosts/`](hosts/) — my nix-darwin Macs and NixOS boxes
- [`modules/`](modules/) — shared system and Home Manager configs
- [`pkgs/`](pkgs/) — custom packages and odds and ends
- [`infra/`](infra/) — UniFi network config

A few private bits live in a separate repo.

## 🔗 Elsewhere

- [Remote rebuilds](docs/remote-nixos-rebuilds.md) — how I rebuild Linux hosts from my Mac
- [homelab](https://github.com/abayomi185/homelab) — hardware notes and wiring
- [home-ops](https://github.com/abayomi185/home-ops) — what runs on the k3s cluster
