# ── OpenBao ──────────────────────────────────────────────
# Transit backend for SOPS (Flux + workstations), so the age key no longer
# lives in the cluster. Single node, raft storage, manual unseal after every
# restart: `bao operator unseal`. Sealed only blocks new decrypts; applied
# secrets keep working.
#
# Host must provide `cloudflare_dns_token` (CF_DNS_API_TOKEN=...) in its
# defaultSopsFile for the ACME DNS-01 challenge.
{config, ...}: let
  domain = "bao.internal.yomitosh.media";
  certDir = config.security.acme.certs.${domain}.directory;
in {
  services.openbao = {
    enable = true;
    settings = {
      api_addr = "https://${domain}:8200";
      cluster_addr = "https://${domain}:8201";
      listener.default = {
        type = "tcp";
        address = "0.0.0.0:8200";
        tls_cert_file = "${certDir}/fullchain.pem";
        tls_key_file = "${certDir}/key.pem";
      };
      storage.raft.path = "/var/lib/openbao";
    };
  };

  # Read certs in place so SIGHUP (reloadServices) picks up renewals.
  systemd.services.openbao = {
    wants = ["acme-${domain}.service"];
    after = ["acme-${domain}.service"];
    serviceConfig.SupplementaryGroups = ["acme"];
  };

  sops.secrets.cloudflare_dns_token = {};

  security.acme = {
    acceptTerms = true;
    certs.${domain} = {
      dnsProvider = "cloudflare";
      environmentFile = config.sops.secrets.cloudflare_dns_token.path;
      reloadServices = ["openbao"];
    };
  };

  networking.firewall.allowedTCPPorts = [8200];
}
