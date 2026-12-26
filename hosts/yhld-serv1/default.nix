{
  inputs,
  outputs,
}:
inputs.nixpkgs-stable.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {inherit inputs outputs;};
  modules = [
    inputs.disko.nixosModules.disko
    ./configuration.nix
    ./hardware-configuration.nix
    ./networking.nix
    ./gpu.nix
    ./check.nix

    # Storage: the Kingston (boot + guest pool), the data disks, the shares
    ./disko-config.nix
    ./storage-base.nix
    ./guest-pool.nix
    ./storage.nix
    ./shares.nix
    ./nas-credentials.nix

    # Guests
    ./incus.nix
    ./instance-tools.nix
    ./instances.nix
    ./backups.nix

    # Deploys other hosts from main
    ./auto-deploy.nix
  ];
}
