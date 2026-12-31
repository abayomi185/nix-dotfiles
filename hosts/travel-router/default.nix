# Raspberry Pi 4 travel-router host entry point.
#
# - Pi 4B (aarch64-linux)
# - Uplink: wlan-up (USB adapter) or eth0, via NetworkManager
# - AP: wlan-ap (onboard CYW43455), 5 GHz; wlan-ap2g (USB adapter), 2.4 GHz
# - Flash via: `nix build .#nixosConfigurations.travel-router.config.system.build.sdImage`
#
# See ./configuration.nix for system config; ./README.md for flashing.
{
  inputs,
  outputs,
  ...
}:
inputs.nixos-raspberrypi.lib.nixosSystem {
  specialArgs = {inherit inputs outputs;};
  modules = [
    # Board support (kernel, bootloader, firmware, DTBs).
    inputs.nixos-raspberrypi.nixosModules.raspberry-pi-4.base
    # Flashable SD image builder (config.system.build.sdImage).
    inputs.nixos-raspberrypi.nixosModules.sd-image
    # Encrypted secrets at activation time.
    inputs.sops-nix.nixosModules.sops
    outputs.nixosModules.sops
    # Available for future nixos-anywhere reinstalls.
    inputs.disko.nixosModules.disko
    ./configuration.nix
  ];
}
