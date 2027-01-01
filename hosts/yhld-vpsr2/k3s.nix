# k3s agent joining the homelab cluster over WireGuard.
#
# Starts as an agent for the initial OS cutover. Promoting to a 3-node HA
# control plane later only requires switching `role = "server"`, opening
# 6443 + 2379-2380 on wg0, and wiring the etcd S3 config.
{
  config,
  inputs,
  ...
}: let
  wg = import ../shared/wireguard.nix {inherit inputs;};
  nodeIp = wg.peers.yhld-vpsr2.address or "10.13.13.20";
in {
  boot.supportedFilesystems = ["nfs"];
  services.rpcbind.enable = true;

  sops.secrets.k3s_token = {};

  systemd.services.k3s = {
    after = ["wg-quick-wg0.service"];
    wants = ["wg-quick-wg0.service"];
  };

  services.k3s = {
    enable = true;
    role = "agent";
    tokenFile = config.sops.secrets.k3s_token.path;
    serverAddr = "https://knode1.internal.yomitosh.media:6443";
    extraFlags = [
      "--node-ip=${nodeIp}"
      "--flannel-iface=wg0"
      # kube-proxy NodePort rules bypass the host firewall; keep them off the public IP
      "--kube-proxy-arg=nodeport-addresses=${nodeIp}/32"
      "--node-taint=dedicated=work:NoSchedule"
      "--node-label=yomitosh.media/role=work"
      "--node-label=yomitosh.media/ingress=true"
      # Reserve headroom for k3s/system (and future etcd) so app spikes can't starve the node
      "--kubelet-arg=kube-reserved=cpu=250m,memory=512Mi"
      "--kubelet-arg=system-reserved=cpu=250m,memory=512Mi"
    ];
  };
}
