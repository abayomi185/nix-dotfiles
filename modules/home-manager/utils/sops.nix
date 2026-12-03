# sops CLI plus a post-quantum (ML-KEM-768 + X25519) age identity at sops'
# default path, generated on first activation. Used by both the CLI and
# sops-nix. Read the recipient with: age-keygen -y ~/.config/sops/age/keys.txt
{
  config,
  lib,
  pkgs,
  ...
}: let
  keyFile = "${config.xdg.configHome}/sops/age/keys.txt";
  # sops on macOS reads here when XDG_CONFIG_HOME is unset
  darwinKeyFile = "${config.home.homeDirectory}/Library/Application Support/sops/age/keys.txt";
in {
  home.packages = with pkgs; [sops];

  sops.age.keyFile = lib.mkDefault keyFile;

  home.activation.sopsAgePqKey = lib.hm.dag.entryBefore ["sops-nix"] (''
      if [ ! -f "${keyFile}" ]; then
        run mkdir -p "${dirOf keyFile}"
        run ${pkgs.age}/bin/age-keygen -pq -o "${keyFile}"
      fi
    ''
    + lib.optionalString pkgs.stdenv.hostPlatform.isDarwin ''
      run mkdir -p "${dirOf darwinKeyFile}"
      run ln -sfn "${keyFile}" "${darwinKeyFile}"
    '');
}
