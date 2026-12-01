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

    # Registers "Linux Boot Manager" first in the firmware boot order, so an
    # unattended reboot comes back here and not into Proxmox with stale guest
    # disks. The Proxmox entry stays for rollback.
    {boot.loader.efi.canTouchEfiVariables = true;}
  ];
}
