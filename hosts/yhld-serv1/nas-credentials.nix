# Share passwords (sambayom, ftpyom) from nix-secrets, decrypted with the
# host SSH key. Kept apart from shares.nix so the VM test runs without them.
{
  config,
  inputs,
  pkgs,
  ...
}: let
  secrets = config.sops.secrets;
in {
  imports = [inputs.sops-nix.nixosModules.sops];

  sops = {
    defaultSopsFile = "${inputs.nix-secrets}/hosts/yhld-serv1/default.enc.yaml";
    secrets.ftpyom-password-hash = {};
    secrets.sambayom-nt-hash = {};
  };

  # Set on every boot, so the existing accounts follow the secrets too
  # (`hashedPasswordFile` only applies when an account is created). Samba
  # keeps its own password database; sambayom is created there on first boot
  # with a throwaway password.
  systemd.services.nas-passwords = {
    description = "Set share passwords from nix-secrets";
    wantedBy = ["samba-smbd.service" "vsftpd.service"];
    before = ["samba-smbd.service" "vsftpd.service"];
    path = [config.services.samba.package pkgs.shadow];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      usermod -p "$(cat ${secrets.ftpyom-password-hash.path})" ftpyom
      if ! pdbedit -L -u sambayom >/dev/null 2>&1; then
        pw=$(head -c 32 /dev/urandom | base64)
        printf '%s\n%s\n' "$pw" "$pw" | pdbedit -a -t -u sambayom >/dev/null
      fi
      pdbedit -u sambayom --set-nt-hash "$(cat ${secrets.sambayom-nt-hash.path})" >/dev/null
    '';
  };
}
