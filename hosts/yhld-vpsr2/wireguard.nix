# WireGuard — outbound client tunnel to the YHLD-VPSR1 hub.
#
# Connecting directly to YHLD-VPSR1 (10.13.13.1) gives the two off-site VPS
# nodes a direct link that does not traverse the home connection, while still
# routing home LANs (10.1.0.0/16) through YHLD-VPSR1 -> firewall.
#
#   yhld-vpsr2  10.13.13.20  <-- wg -->  10.13.13.1  yhld-vpsr1 (hub)
#
# Register `yhld-vpsr2` in nix-secrets/shared/wireguard.nix and store its
# private key in nix-secrets/hosts/yhld-vpsr2/default.enc.yaml under
# `wireguard/privateKey`.
{
  config,
  inputs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
  peerAddress = wg.peers.yhld-vpsr2.address or "10.13.13.20";
in {
  sops.secrets."wireguard/privateKey" = {};

  # Resolve internal.yomitosh.media via YHLD-VPSR1's dnsmasq once wg0 is up,
  # falling back to public DNS (e.g. during boot before wg0 connects).
  networking.nameservers = ["10.13.13.1" "1.1.1.1"];

  systemd.services.wg-quick-wg0 = {
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 10;
    };
  };

  networking.wg-quick.interfaces.wg0 = {
    address = ["${peerAddress}/24"];
    privateKeyFile = config.sops.secrets."wireguard/privateKey".path;

    peers = [
      {
        inherit (wg.hub) publicKey endpoint;
        allowedIPs = [
          "10.13.13.0/24"
          "10.1.0.0/16"
        ];
        persistentKeepalive = 25;
      }
    ];
  };
}
