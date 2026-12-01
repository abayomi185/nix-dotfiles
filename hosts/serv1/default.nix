{
  inputs,
  outputs,
}:
inputs.nixpkgs-stable.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {inherit inputs outputs;};
  modules = [
    inputs.disko.nixosModules.disko
    ./base.nix

    # Installed system only: these own disks, data and CT 202's addresses.
    ./disko-config.nix
    ./storage.nix
    ./shares.nix
    ./instances.nix
    ./backups.nix
  ];
}
