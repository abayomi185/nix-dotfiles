# RTX 3090: the host loads the driver and containers get the device nodes
# (Incus `gpu` device). Nothing is passed through to a VM.
{
  config,
  lib,
  ...
}: {
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "nvidia-x11";

  # Enables hardware.nvidia; no X server is started.
  services.xserver.videoDrivers = ["nvidia"];
  hardware.nvidia = {
    # Pinned to match the userspace inside machine-learning (CT 250), which
    # must be the same version as the kernel module. Hashes are nixpkgs'.
    # TODO(D5): or drop the pin and give the container `nvidia.runtime`.
    package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
      version = "595.71.05";
      sha256_64bit = "sha256-NiA7iWC35JyKQva6H1hjzeNKBek9KyS3mK8G3YRva4I=";
      openSha256 = "sha256-Lfz71QWKM6x/jD2B22SWpUi7/og30HRlXg1kL3EWzEw=";
      persistencedSha256 = "sha256-Z/6IvEEa/XfZ5F5qoSIPvXJLGtscYVqjFxHZaN/M2Ts=";
      useSettings = false;
    };
    open = true;
    nvidiaSettings = false;
    # Keeps the card initialised with no client, so it idles in P8 (~24 W).
    nvidiaPersistenced = true;
  };

  systemd.services.nvidia-power-limit = {
    description = "Cap GPU power draw at 100 W";
    wantedBy = ["multi-user.target"];
    # The limit is lost when the driver unloads; persistenced holds it loaded.
    after = ["nvidia-persistenced.service"];
    # Also creates the device nodes before instances start.
    before = ["incus.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${config.hardware.nvidia.package.bin}/bin/nvidia-smi -i 0 -pl 100";
    };
  };
}
