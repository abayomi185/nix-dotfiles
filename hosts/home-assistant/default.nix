{
  inputs,
  outputs,
}:
# Master until nixos-unstable has HA >= 2026.12.2 (orjson security fix), then
# back to nixpkgs-unstable. HA cannot downgrade, so never go to stable.
inputs.nixpkgs-master.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {inherit inputs outputs;};
  modules = [
    inputs.disko.nixosModules.disko
    inputs.sops-nix.nixosModules.sops
    outputs.nixosModules.sops
    ../nixos-anywhere/disk-config.nix
    ./configuration.nix
  ];
}
