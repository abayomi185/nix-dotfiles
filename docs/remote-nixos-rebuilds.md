# Remote NixOS rebuilds from macOS

Build on `yhld-serv1` and activate on the target. Small guests such as the
firewall can run out of memory during a build and take the network down.

```sh
nix shell nixpkgs#nixos-rebuild -c nixos-rebuild switch \
  --flake .#<hostname> \
  --target-host root@<hostname-or-ip> \
  --build-host root@yhld-serv1.internal.yomitosh.media
```

For off-site targets, add `--use-substitutes` so the target can fetch cached
paths directly. For a non-root account with passwordless sudo, use
`--target-host <user>@<hostname-or-ip>` and add `--use-remote-sudo`.

Your Mac evaluates private inputs such as `nix-secrets` and copies encrypted
sources to the builder. The builder needs no GitHub access for those inputs.
During activation, `sops-nix` decrypts secrets on the target using its configured
age identity, such as `/etc/ssh/ssh_host_ed25519_key`.
