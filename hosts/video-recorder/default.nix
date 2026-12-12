{
  inputs,
  outputs,
}:
inputs.nixpkgs-stable.lib.nixosSystem {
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
