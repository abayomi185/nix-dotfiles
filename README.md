# nix-dotfiles

My [flake](flake.nix) for keeping a couple of Macs and a small NixOS homelab mostly in sync.
Some modules are tidy. Others still have late-night fixes I keep meaning to clean up.

## Layout

- [`hosts/`](hosts/) — my nix-darwin Macs and NixOS boxes
- [`modules/`](modules/) — shared system and Home Manager configs
- [`pkgs/`](pkgs/) — custom packages and odds and ends
- [`infra/`](infra/) — UniFi network config

Secrets live in a private repo and get decrypted by `sops-nix`.

## Elsewhere

- [Remote rebuilds](docs/remote-nixos-rebuilds.md) — how I rebuild Linux hosts from my Mac
- [homelab](https://github.com/abayomi185/homelab) — hardware notes and wiring
- [home-ops](https://github.com/abayomi185/home-ops) — what runs on the k3s cluster
