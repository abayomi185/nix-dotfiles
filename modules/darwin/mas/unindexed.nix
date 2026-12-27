# App Store apps that `mas list` can't see (no App Store metadata in Spotlight).
# Declaring them stops cleanup uninstalling them if they show up later; skipping
# them stops brew reinstalling them on every activation.
{pApps}: {lib, ...}: {
  homebrew.masApps = pApps;
  nix-homebrew.extraEnv.HOMEBREW_BUNDLE_MAS_SKIP =
    lib.concatMapStringsSep " " toString (lib.attrValues pApps);
}
