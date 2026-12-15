{
  config,
  lib,
  pkgs,
  ...
}: let
  # Fixed-path copy so the Accessibility grant survives brew upgrades; see
  # ../skhd/default.nix. yabai is signed with a stable cert, so the grant
  # carries across versions.
  bin = "/usr/local/libexec/yabai";
  user = config.system.primaryUser;

  yabaiConfig = {
    window_placement = "second_child";
    window_opacity = "off";
    window_opacity_duration = 0.00;
    active_window_opacity = 1.0;
    auto_balance = "off";
    split_ratio = 0.50;
    mouse_modifier = "ctrl";
    mouse_action2 = "resize";
    mouse_action1 = "move";
    layout = "bsp";
    top_padding = 2;
    bottom_padding = 2;
    left_padding = 2;
    right_padding = 2;
    window_gap = 12;
  };

  yabairc = pkgs.writeScript "yabairc" ''
    #!/bin/sh
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "yabai -m config ${k} ${toString v}") yabaiConfig)}
    ${builtins.readFile ./yabairc}
  '';
in {
  # Installed with Homebrew rather than Nix; see ../skhd/default.nix for why.
  homebrew.taps = [
    {
      name = "asmvik/formulae"; # koekeishiya/formulae was renamed
      trusted = true;
    }
  ];
  homebrew.brews = ["asmvik/formulae/yabai"];

  environment.etc."yabairc".source = yabairc;

  # Define the LaunchAgent directly instead of via services.yabai so the plist
  # contains no /nix/store paths and stays untouched across flake updates.
  launchd.user.agents.yabai.serviceConfig = {
    ProgramArguments = [bin "-c" "/etc/yabairc"];
    KeepAlive = true;
    RunAtLoad = true;
    EnvironmentVariables = {
      PATH = "/usr/local/libexec:/opt/homebrew/bin:${config.environment.systemPath}";
    };
  };

  # Runs after the homebrew step. Restart only when the binary or config changed.
  system.activationScripts.postActivation.text = ''
    yabai_restart=
    if [ -x /opt/homebrew/bin/yabai ] && ! cmp -s /opt/homebrew/bin/yabai ${bin}; then
      mkdir -p /usr/local/libexec
      cp /opt/homebrew/bin/yabai ${bin}.new
      mv -f ${bin}.new ${bin}
      yabai_restart=1
    fi
    if ! cmp -s /etc/yabairc /run/current-system/etc/yabairc; then
      yabai_restart=1
    fi
    if [ -n "$yabai_restart" ]; then
      launchctl kickstart -k "gui/$(id -u "${user}")/org.nixos.yabai" || true
    fi
  '';
}
