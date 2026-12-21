# aarch64-linux builder VM (QEMU with HVF, so native speed on Apple Silicon)
# for Pi images such as travel-router.
# Changing `config` needs a running builder: on a new Mac, switch once with
# only `enable = true`, then with this module.
{
  nix.linux-builder = {
    enable = true;
    # Wiped on restart; the VM is scratch space.
    ephemeral = true;
    maxJobs = 8;
    config.virtualisation = {
      cores = 8;
      darwin-builder = {
        memorySize = 16 * 1024;
        diskSize = 80 * 1024;
      };
    };
  };
}
