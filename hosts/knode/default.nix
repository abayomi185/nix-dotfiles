{
  inputs,
  outputs,
  pClusterInterface ? "eth1",
  pClusterAddress ? null,
  pDiskDevice ? "/dev/sda",
  pNodeId,
  pNodeLabels ? [],
  pNodeTaints ? [],
  pK3sRole ? "agent",
  pK3sClusterInit ? false,
  pK3sServerId ? "1",
}:
inputs.nixpkgs-stable.lib.nixosSystem {
  system = "x86_64-linux";
  specialArgs = {
    inherit
      inputs
      outputs
      pClusterInterface
      pClusterAddress
      pDiskDevice
      pNodeId
      pNodeLabels
      pNodeTaints
      pK3sRole
      pK3sServerId
      pK3sClusterInit
      ;
  };
  modules = [
    inputs.disko.nixosModules.disko
    ./configuration.nix
    inputs.sops-nix.nixosModules.sops
    outputs.nixosModules.sops
    inputs.i915-sriov.nixosModules.default
  ];
}
