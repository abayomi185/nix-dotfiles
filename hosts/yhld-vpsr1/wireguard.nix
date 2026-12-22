# VPS WireGuard hub — reuses the legacy vps-arm64 tunnel identity so every
# existing peer keeps the same server key during the cutover.
#
# Peers come from the shared registry (nix-secrets shared/wireguard.nix).
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
  peersConf = pkgs.writeText "wg0-peers.conf" (lib.concatMapStrings (peer: ''
      [Peer]
      PublicKey = ${peer.publicKey}
      AllowedIPs = ${lib.concatStringsSep "," peer.allowedIPs}
    '')
    config.networking.wg-quick.interfaces.wg0.peers);
in {
  sops.secrets."wireguard/privateKey" = {};

  boot.kernel.sysctl."net.ipv4.ip_forward" = "1";
  boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = "1";

  networking.nameservers = ["10.13.13.2" "8.8.8.8"];

  networking.nat = {
    enable = true;
    enableIPv6 = true;
    externalInterface = "ens18";
    internalInterfaces = ["wg0"];
  };

  # Only the WireGuard listener is public; DNS, kubelet and flannel stay on wg0.
  networking.firewall.allowedUDPPorts = [wg.hub.listenPort];
  networking.firewall.interfaces.wg0 = {
    allowedTCPPorts = [53 10250];
    allowedUDPPorts = [53 8472];
  };

  # VPN clients use this as DNS: internal zones go to the firewall's Unbound.
  services.dnsmasq = {
    enable = true;
    settings = {
      bind-interfaces = true;
      interface = "wg0";
      server = [
        "/internal.yomitosh.media/10.13.13.2"
        "/local.yomitosh.media/10.13.13.2"
        "8.8.8.8"
        "8.8.4.4"
      ];
    };
  };

  # dnsmasq binds to wg0; at boot it otherwise races wg-quick, fails with
  # "unknown interface wg0" and hits the restart limit, leaving VPN DNS down.
  systemd.services.dnsmasq = {
    after = ["wg-quick-wg0.service"];
    wants = ["wg-quick-wg0.service"];
  };

  # Restarting wg-quick deletes wg0, and with it flannel.1 and the VPS's routes to
  # every other node's pods. Any change to the unit (a new peer, a package bump)
  # would do that on deploy, so sync the config into the live interface instead.
  # Only the keys, port and peers are synced: after changing the address, MTU,
  # hooks or a peer's extra allowedIPs (routes), restart wg-quick-wg0 by hand.
  systemd.services.wg-quick-wg0 = {
    reloadIfChanged = true;
    # syncconf clears the private key if it's missing, so read it first: under
    # `set -e` an unreadable key aborts here with the tunnel untouched.
    reload = ''
      key=$(cat ${config.sops.secrets."wireguard/privateKey".path})
      [ -n "$key" ]
      wg syncconf wg0 <(
        printf '[Interface]\nPrivateKey = %s\nListenPort = %s\n' "$key" ${toString wg.hub.listenPort}
        cat ${peersConf}
      )
    '';
  };

  networking.wg-quick.interfaces.wg0 = {
    address = ["${wg.hub.address}/24"];
    privateKeyFile = config.sops.secrets."wireguard/privateKey".path;
    inherit (wg.hub) listenPort;

    postUp = ''
      ${pkgs.iptables}/bin/iptables -A FORWARD -i wg0 -j ACCEPT
      ${pkgs.iptables}/bin/iptables -A FORWARD -o wg0 -j ACCEPT
      ${pkgs.iptables}/bin/iptables -t nat -A POSTROUTING -o ens18 -j MASQUERADE
    '';
    preDown = ''
      ${pkgs.iptables}/bin/iptables -D FORWARD -i wg0 -j ACCEPT
      ${pkgs.iptables}/bin/iptables -D FORWARD -o wg0 -j ACCEPT
      ${pkgs.iptables}/bin/iptables -t nat -D POSTROUTING -o ens18 -j MASQUERADE
    '';

    peers =
      lib.mapAttrsToList (_: peer: {
        inherit (peer) publicKey;
        allowedIPs = ["${peer.address}/32"] ++ peer.allowedIPs or [];
      })
      wg.peers;
  };

  # Home LANs behind the firewall peer.
  networking.interfaces.wg0.ipv4.routes = map (address: {
    inherit address;
    prefixLength = 24;
    via = wg.peers.firewall.address;
  }) ["10.1.10.0" "10.1.50.0" "10.1.1.0"];
}
