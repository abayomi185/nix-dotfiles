{config, ...}: {
  boot.supportedFilesystems = ["nfs"];
  services.rpcbind.enable = true;

  sops.secrets.k3s_token = {};

  # flannel runs over wg0. If wg0 is recreated, flannel recreates flannel.1 but not
  # its routes to the other nodes, so k3s has to restart with the tunnel. A deploy
  # stops wg-quick, then starts it: partOf covers the stop, wantedBy the start.
  systemd.services.k3s = {
    after = ["wg-quick-wg0.service"];
    wants = ["wg-quick-wg0.service"];
    partOf = ["wg-quick-wg0.service"];
    wantedBy = ["wg-quick-wg0.service"];
  };

  services.k3s = {
    enable = true;
    role = "agent";
    tokenFile = config.sops.secrets.k3s_token.path;
    serverAddr = "https://knode1.internal.yomitosh.media:6443";
    # As in hosts/knode: release NFS (over wg0) before the network goes.
    gracefulNodeShutdown = {
      enable = true;
      shutdownGracePeriod = "90s";
    };
    extraFlags = [
      "--node-ip=10.13.13.1"
      "--flannel-iface=wg0"
      # kube-proxy NodePort rules bypass the host firewall; keep them off the public IP
      "--kube-proxy-arg=nodeport-addresses=10.13.13.1/32"
      "--node-taint=dedicated=vps-public:NoSchedule"
      "--node-label=yomitosh.media/role=vps-public"
      "--node-label=yomitosh.media/ingress=true"
    ];
  };
}
