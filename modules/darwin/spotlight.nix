# Keep Spotlight out of code, worktrees, node_modules and agent state.
# Spotlight has no glob exclusions, so whole roots go in its privacy list.
# Needs Full Disk Access for the terminal running darwin-rebuild.
{
  config,
  lib,
  ...
}: let
  inherit (config.users.users.${config.system.primaryUser}) home;
  plist = "/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist";
  excluded = map (p: "${home}/${p}") [
    "w-projek"
    "h-projek"
    "s-projek"
    "m-projek"
    "oss-projek"
    "nix-dotfiles"
    "nix-dotfiles.wt"
    "nix-secrets"
    "nix-secrets.wt"
    ".cache"
    ".claude"
    ".codex"
    ".t3"
  ];
in {
  system.activationScripts.postActivation.text = ''
    echo "configuring spotlight exclusions..." >&2
    pb=/usr/libexec/PlistBuddy
    if ! $pb -c Print ${plist} >/dev/null 2>&1; then
      echo "warning: can't read ${plist}; grant Full Disk Access to your terminal" >&2
    else
      $pb -c "Print :Exclusions" ${plist} >/dev/null 2>&1 || $pb -c "Add :Exclusions array" ${plist}
      changed=
      for p in ${lib.escapeShellArgs excluded}; do
        if ! $pb -c "Print :Exclusions" ${plist} | grep -qxF "    $p"; then
          $pb -c "Add :Exclusions: string $p" ${plist}
          changed=1
        fi
      done
      if [ -n "$changed" ]; then killall mds 2>/dev/null || true; fi
    fi
  '';
}
