# WAN shaping — CAKE caps this network's share of the shared house line,
# leaving the rest for the house. Set rates a little under the real line
# speed so the queue (and latency) is managed here, not in the ISP router.
{pkgs, ...}: let
  down = "300mbit";
  up = "45mbit";
  tc = "${pkgs.iproute2}/bin/tc";
  ip = "${pkgs.iproute2}/bin/ip";
in {
  systemd.services.wan-shaping = {
    description = "CAKE shaping on wan0";
    after = ["sys-subsystem-net-devices-wan0.device"];
    bindsTo = ["sys-subsystem-net-devices-wan0.device"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # Upload: shape wan0 egress.
      ${tc} qdisc replace dev wan0 root cake bandwidth ${up} nat
      # Download: redirect wan0 ingress to an IFB and shape its egress.
      ${ip} link show ifb-wan0 >/dev/null 2>&1 || ${ip} link add ifb-wan0 type ifb
      ${ip} link set ifb-wan0 up
      ${tc} qdisc replace dev wan0 handle ffff: ingress
      ${tc} filter replace dev wan0 parent ffff: protocol all prio 1 matchall \
        action mirred egress redirect dev ifb-wan0
      ${tc} qdisc replace dev ifb-wan0 root cake bandwidth ${down} ingress nat
    '';
    preStop = ''
      ${tc} qdisc del dev wan0 root 2>/dev/null || true
      ${tc} qdisc del dev wan0 ingress 2>/dev/null || true
      ${ip} link del ifb-wan0 2>/dev/null || true
    '';
  };
}
