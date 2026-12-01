{
  inputs,
  outputs,
}: let
  # Boots from the SN5100 and runs Incus on the guest pool. Owns no data
  # disk, share or guest, so it is also the `trial` boot entry.
  core = [
    inputs.disko.nixosModules.disko
    ./base.nix
    ./disko-config.nix
    ./guest-pool.nix

    # Registers "Linux Boot Manager" first in the firmware boot order, so an
    # unattended reboot comes back here and not into Proxmox with stale guest
    # disks. The Proxmox entry stays for rollback.
    {boot.loader.efi.canTouchEfiVariables = true;}
  ];
in
  inputs.nixpkgs-stable.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = {inherit inputs outputs;};
    modules =
      core
      ++ [
        # These own the data disks, the shares, CT 202's addresses and the
        # guests.
        ./storage.nix
        ./shares.nix
        ./instances.nix
        ./backups.nix

        # Safe boot entry: the box under the real kernel, drivers, network
        # and guest pool, with every data disk left unmounted. Incus only
        # starts on the first `incus` command; it then starts any guest
        # that is set to autostart.
        {
          specialisation.trial = {
            inheritParentConfig = false;
            configuration = {
              imports = core;
              virtualisation.incus.socketActivation = true;
              # Socket activation drops incus-startup, whose ExecStop is what
              # shuts guests down cleanly on reboot.
              systemd.services.incus-startup.wantedBy = ["incus.service"];
            };
          };
        }
      ];
  }
