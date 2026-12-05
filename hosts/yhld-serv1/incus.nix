# Incus daemon, UI and profiles. Preseed is re-applied on every boot; it
# creates and updates but never deletes, and it cannot declare instances
# (see instance-tools.nix). The storage pool `default` comes from guest-pool.nix.
{
  virtualisation.incus = {
    enable = true;
    # Replaces the Proxmox GUI. Browser access needs a trusted client
    # certificate (see README).
    ui.enable = true;
    preseed = {
      config."core.https_address" = "10.1.5.12:8443";
      profiles = [
        {
          name = "default";
          description = "Root disk and daily snapshots; NICs are per instance";
          config = {
            "snapshots.schedule" = "@daily";
            "snapshots.expiry" = "7d";
          };
          devices.root = {
            type = "disk";
            path = "/";
            pool = "default";
          };
        }
        {
          name = "vm";
          description = "Guests installed outside Incus: unsigned boot loaders";
          config."security.secureboot" = "false";
        }
      ];
    };
  };
  networking.firewall.interfaces.vmbr0.allowedTCPPorts = [8443];

  # PCI passthrough (`pci` devices) rebinds the device to vfio-pci at start.
  boot.kernelModules = ["vfio-pci"];
}
