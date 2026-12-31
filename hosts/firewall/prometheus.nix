# Prometheus monitoring stack: exporters + Prometheus server + Grafana
#
# Exporters (firewall metrics exposed to any Prometheus scraper):
#   - node_exporter (netdev/netstat/textfile) → :9100
#   - unbound_exporter (DNS query stats)      → :9167
#   - dnsmasq_exporter (DHCP/lease stats)     → :9153
#
# Prometheus scrapes the local exporters and the travel router's node_exporter,
# and serves at :9090.
# Grafana dashboards at :3000, or https://grafana.local.yomitosh.media (route in
# home-ops). Login: admin, password in nix-secrets hosts/firewall/default.enc.yaml.
{
  config,
  inputs,
  pkgs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
in {
  # ── Exporters ───────────────────────────────────────────────────────────
  services.prometheus.exporters = {
    # System / network interface metrics (bandwidth, drops, errors).
    node = {
      enable = true;
      port = 9100;
      enabledCollectors = [
        "netdev"
        "netstat"
        "textfile"
      ];
      extraFlags = [
        "--collector.textfile.directory=/var/lib/node_exporter/textfile_collector"
      ];
      # Listen on all interfaces so K8s cluster (vlan-infra) can scrape later.
      listenAddress = "0.0.0.0";
    };

    # Unbound recursive resolver statistics (queries, cache, recursion).
    unbound = {
      enable = true;
      port = 9167;
      listenAddress = "0.0.0.0";
    };

    # Dnsmasq DHCP / DNS lease metrics.
    dnsmasq = {
      enable = true;
      port = 9153;
      listenAddress = "0.0.0.0";
      leasesPath = "/var/lib/dnsmasq/dnsmasq.leases";
    };
  };

  # ── Prometheus server ─────────────────────────────────────────────────
  services.prometheus = {
    enable = true;
    port = 9090;
    listenAddress = "0.0.0.0";

    scrapeConfigs = [
      {
        job_name = "firewall-node";
        scrape_interval = "15s";
        static_configs = [{targets = ["localhost:9100"];}];
      }
      {
        job_name = "firewall-unbound";
        scrape_interval = "15s";
        static_configs = [{targets = ["localhost:9167"];}];
      }
      {
        job_name = "firewall-dnsmasq";
        scrape_interval = "15s";
        static_configs = [{targets = ["localhost:9153"];}];
      }
      {
        job_name = "firewall-blocky";
        scrape_interval = "15s";
        static_configs = [{targets = ["localhost:4000"];}];
      }
      {
        # Over WireGuard; gaps while the Pi is off or its VPN is down.
        job_name = "travel-router-node";
        scrape_interval = "60s";
        static_configs = [{targets = ["${wg.peers.travel-router.address}:9100"];}];
      }
    ];

    # 90 days of the firewall's own targets at ~15 s is ~200 MiB.
    retentionTime = "90d";
  };

  # ── Grafana ────────────────────────────────────────────────────────────
  sops.secrets."grafana/adminPassword".owner = "grafana";

  services.grafana = {
    enable = true;
    settings = {
      server = {
        http_port = 3000;
        http_addr = "0.0.0.0";
      };
      security = {
        admin_user = "admin";
        # Only read when Grafana creates its database.
        admin_password = "$__file{${config.sops.secrets."grafana/adminPassword".path}}";
        # Hardcoded; NixOS 26.05 removed the default. Internal monitoring only.
        secret_key = "c032aaa2061bd49212b49b9cb09ec9bc9d332ab038cfcc513fbd154431720668";
      };
    };

    # Provision Prometheus as the default datasource and dashboard.
    provision = {
      enable = true;
      datasources.settings.datasources = [
        {
          name = "Prometheus";
          type = "prometheus";
          uid = "prometheus";
          access = "proxy";
          url = "http://localhost:9090";
          isDefault = true;
        }
      ];

      dashboards.settings.providers = [
        {
          name = "firewall";
          options.path = ./dashboards;
        }
      ];
    };
  };

  # ── DHCP lease metrics collector ───────────────────────────────────────
  # Parses dnsmasq leases and writes per-hostname/IP Prometheus metrics
  # so Grafana can display a hostname→IP table.
  systemd.services.dhcp-lease-metrics = {
    description = "Write dnsmasq DHCP lease metrics for node_exporter textfile collector";
    path = with pkgs; [coreutils gawk];
    serviceConfig = {
      Type = "oneshot";
      User = "root";
      ExecStart = pkgs.writeShellScript "dhcp-lease-metrics" ''
        set -e
        out="/var/lib/node_exporter/textfile_collector"
        tmp="$out/dhcp_leases.prom.tmp"
        mkdir -p "$out"
        echo '# HELP dnsmasq_dhcp_lease_info Per-lease hostname/IP mapping (1 = active).' > "$tmp"
        echo '# TYPE dnsmasq_dhcp_lease_info gauge' >> "$tmp"
        awk 'NF { printf "dnsmasq_dhcp_lease_info{hostname=\"%s\",ip=\"%s\",mac=\"%s\"} 1\n", $4, $3, $2 }' \
          /var/lib/dnsmasq/dnsmasq.leases >> "$tmp"
        mv "$tmp" "$out/dhcp_leases.prom"
      '';
    };
  };

  systemd.timers.dhcp-lease-metrics = {
    description = "Collect DHCP lease metrics every 60s";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "60s";
      AccuracySec = "5s";
    };
  };
}
