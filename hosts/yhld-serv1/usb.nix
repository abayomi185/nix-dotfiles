# USB trial stick for YHLD-SERV1; see README.md. The disk image is
# `config.system.build.image` (packages.x86_64-linux.yhld-serv1-usb-image).
{
  inputs,
  outputs,
}:
inputs.nixpkgs-stable.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {inherit inputs outputs;};
  modules = [
    ./base.nix
    ./trial.nix

    # The `raw-efi` image variant: GPT, ESP and an ext4 root that grows to
    # fill the stick on first boot, so the trial keeps its state.
    ({modulesPath, ...}: {
      imports = [(modulesPath + "/virtualisation/disk-image.nix")];
      image = {
        format = "raw";
        baseName = "yhld-serv1-usb";
      };
    })
  ];
}
