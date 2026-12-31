{
  config,
  inputs,
  lib,
  pkgs,
  pClusterInterface ? "eth1",
  pClusterAddress ? null,
  pK3sClusterInit,
  pK3sRole,
  pK3sServerId,
  pNodeId,
  pNodeLabels ? [],
  pNodeTaints ? [],
  ...
}: let
  timeZone = "Europe/London";
  defaultLocale = "en_GB.UTF-8";
  isIntelGpuNode = pNodeId == "4";
  isNvidiaGpuNode = pNodeId == "6";
  isServer = pK3sRole == "server";
in {
  imports =
    [
      ./disk-config.nix
      ./hardware-configuration.nix
      ../shared/incus-guest.nix
    ]
    ++ lib.optionals isNvidiaGpuNode [./nvidia.nix];

  nix.settings = {
    auto-optimise-store = true;
    experimental-features = ["nix-command" "flakes"];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # Log crashes but never write the core: a crashing container (e.g. headless
  # Chrome) can dump ~30 GB and put the node under DiskPressure. Both are
  # needed; with Storage=none alone the core still goes to disk for processing.
  systemd.coredump.settings.Coredump = {
    Storage = "none";
    ProcessSizeMax = 0;
  };

  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  networking.hostName = "knode${pNodeId}";
  networking.usePredictableInterfaceNames = lib.mkForce false;

  boot.supportedFilesystems = ["nfs"];
  services.rpcbind.enable = true;

  sops = {
    age.sshKeyPaths = ["/root/.ssh/id_ed25519"];
    defaultSopsFile = "${inputs.nix-secrets}/hosts/knode/default.enc.yaml";
    secrets =
      {
        k3s_token = {};
      }
      // lib.optionalAttrs isServer {
        etcd_s3_endpoint = {};
        etcd_s3_access_key = {};
        etcd_s3_secret_key = {};
      };
  };

  # etcd snapshots to R2 (home account, bucket home-lab-etcd-snapshots).
  # k3s prunes local and S3 copies beyond the retention count.
  sops.templates."k3s-config.yaml" = lib.mkIf isServer {
    restartUnits = ["k3s.service"];
    content = ''
      etcd-snapshot-schedule-cron: "0 */6 * * *"
      etcd-snapshot-retention: 28
      etcd-s3: true
      etcd-s3-endpoint: ${config.sops.placeholder.etcd_s3_endpoint}
      etcd-s3-region: auto
      etcd-s3-bucket: home-lab-etcd-snapshots
      etcd-s3-access-key: ${config.sops.placeholder.etcd_s3_access_key}
      etcd-s3-secret-key: ${config.sops.placeholder.etcd_s3_secret_key}
    '';
  };

  # The root disk is small and shared with etcd and container images; a full disk
  # takes k3s down, so keep the journal bounded.
  services.journald.settings.Journal = {
    SystemMaxUse = "500M";
    SystemKeepFree = "2G";
  };

  services.openssh.enable = true;
  users.users.root.openssh.authorizedKeys.keys = import ../shared/authorized-keys.nix {inherit inputs;};
  services.qemuGuest.enable = true;

  # knode4 gets an SR-IOV VF of the host iGPU, which needs the patched i915 driver.
  hardware.enableRedistributableFirmware = isIntelGpuNode;
  boot.extraModulePackages = lib.optionals isIntelGpuNode [pkgs.i915-sriov];
  boot.kernelParams = lib.optionals isIntelGpuNode ["i915.enable_guc=3" "module_blacklist=xe"];

  time.timeZone = timeZone;

  i18n = {
    defaultLocale = defaultLocale;
    extraLocaleSettings = {
      LC_ADDRESS = defaultLocale;
      LC_IDENTIFICATION = defaultLocale;
      LC_MEASUREMENT = defaultLocale;
      LC_MONETARY = defaultLocale;
      LC_NAME = defaultLocale;
      LC_NUMERIC = defaultLocale;
      LC_PAPER = defaultLocale;
      LC_TELEPHONE = defaultLocale;
      LC_TIME = defaultLocale;
    };
  };

  networking.useDHCP = false;
  networking.interfaces =
    {
      eth0 = {
        useDHCP = true;
      };
    }
    // lib.optionalAttrs (pClusterAddress != null) {
      "${pClusterInterface}" = {
        ipv4.addresses = [
          {
            address = pClusterAddress;
            prefixLength = 24;
          }
        ];
      };
    };

  networking.firewall.allowedTCPPorts = [
    6443 # k3s: required so that pods can reach the API server (running on port 6443 by default)
    2379 # k3s, etcd clients: required if using a "High Availability Embedded etcd" configuration
    2380 # k3s, etcd peers: required if using a "High Availability Embedded etcd" configuration
    10250 # kubelet: metrics-server scrapes every node directly
  ];
  networking.firewall.allowedUDPPorts = [
    8472 # k3s, flannel: required if using multi-node for inter-node networking
  ];

  programs.git = {
    enable = true;
    config = {
      pull.rebase = true;
    };
  };

  services.k3s = {
    enable = true;
    role = pK3sRole; # "server" or "agent"
    tokenFile = config.sops.secrets.k3s_token.path;
    clusterInit = pK3sClusterInit;
    configPath = lib.mkIf isServer config.sops.templates."k3s-config.yaml".path;
    disable = lib.optionals (pK3sRole == "server") [
      "traefik"
      "servicelb"
    ];
    extraFlags =
      lib.optionals (pK3sRole == "server") [
        "--tls-san=knode${pNodeId}.internal.yomitosh.media"
        # Encrypt Secrets at rest in etcd
        "--secrets-encryption"
      ]
      ++ lib.optionals (pK3sRole == "server" && pClusterAddress != null) [
        "--tls-san=knode${pNodeId}.cluster.internal.yomitosh.media"
      ]
      ++ map (label: "--node-label=${label}") pNodeLabels
      ++ map (taint: "--node-taint=${taint}") pNodeTaints;
    # Stop the pods before the node goes down. Otherwise the network goes first
    # and the shutdown hangs on their NFS mounts. The period, minus 10 s for
    # critical pods, has to outlast the pods' own grace periods (Traefik: 60 s),
    # or their mounts are not waited for.
    gracefulNodeShutdown = {
      enable = true;
      shutdownGracePeriod = "90s";
    };
    serverAddr =
      if pK3sServerId != ""
      then
        if pClusterAddress != null
        then "https://knode${pK3sServerId}.cluster.internal.yomitosh.media:6443"
        else "https://knode${pK3sServerId}.internal.yomitosh.media:6443"
      else "";
  };

  system.stateVersion = "24.05";
}
