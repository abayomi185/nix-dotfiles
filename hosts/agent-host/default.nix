{
  inputs,
  outputs,
}:
inputs.nixpkgs-stable.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {inherit inputs outputs;};
  modules = [
    inputs.disko.nixosModules.disko
    inputs.home-manager-stable.nixosModules.home-manager
    {
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.extraSpecialArgs = {inherit inputs outputs;};
      home-manager.users.yomi = import ./home.nix;
    }
    ../nixos-anywhere/disk-config.nix
    ./configuration.nix
  ];
}
