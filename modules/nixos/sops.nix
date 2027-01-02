# Post-quantum (ML-KEM-768 + X25519) age identity for sops-nix, generated on
# first activation. Read the recipient with:
#   ssh root@<host> age-keygen -y /var/lib/sops-nix/key.txt
{
  config,
  lib,
  pkgs,
  ...
}: let
  keyFile = "/var/lib/sops-nix/key.txt";
in {
  sops.age.keyFile = lib.mkDefault keyFile;

  system.activationScripts = {
    sopsAgePqKey = ''
      if [ ! -f ${keyFile} ]; then
        mkdir -p ${dirOf keyFile}
        ${pkgs.age}/bin/age-keygen -pq -o ${keyFile}
      fi
    '';
    # sops-nix only defines setupSecrets once the host has secrets, so a new
    # host can deploy first to generate its key, then get secrets.
    setupSecrets = lib.mkIf (config.sops.secrets != {}) {deps = ["sopsAgePqKey"];};
  };
}
