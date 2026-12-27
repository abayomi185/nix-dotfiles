{config, ...}: let
  # macOS keys Accessibility/Input grants to a binary's real path. Brew's
  # /opt/homebrew/bin/skhd is a symlink into Cellar/skhd/<version>/, so each
  # upgrade looks like a new app and re-prompts. Run a copy at a fixed path.
  bin = "/usr/local/libexec/skhd";
  user = config.system.primaryUser;
in {
  # Installed with Homebrew rather than Nix: `nix store optimise` gives store
  # binaries extra paths, and macOS permission checks sometimes land on an
  # ungranted one, dropping skhd's key events. A brew binary has one path.
  homebrew.taps = [
    {
      name = "asmvik/formulae"; # koekeishiya/formulae was renamed
      trusted = true;
    }
  ];
  homebrew.brews = ["asmvik/formulae/skhd"];

  environment.etc."skhdrc".text = builtins.readFile ./skhdrc;

  # Define the LaunchAgent directly instead of via services.skhd so the plist
  # contains no /nix/store paths and stays untouched across flake updates.
  launchd.user.agents.skhd.serviceConfig = {
    ProgramArguments = [bin "-c" "/etc/skhdrc"];
    KeepAlive = true;
    ProcessType = "Interactive";
    EnvironmentVariables = {
      SHELL = "/bin/bash"; # Runs the bindings; zsh would reset PATH in /etc/zshenv
      PATH = "/usr/local/libexec:/opt/homebrew/bin:${config.environment.systemPath}";
    };
  };

  # Runs after the homebrew step. Restart only when the binary changed;
  # hot-reload in place when only skhdrc changed.
  system.activationScripts.postActivation.text = ''
    if [ -x /opt/homebrew/bin/skhd ] && ! cmp -s /opt/homebrew/bin/skhd ${bin}; then
      mkdir -p /usr/local/libexec
      cp /opt/homebrew/bin/skhd ${bin}.new
      mv -f ${bin}.new ${bin}
      launchctl kickstart -k "gui/$(id -u "${user}")/org.nixos.skhd" || true
    elif ! cmp -s /etc/skhdrc /run/current-system/etc/skhdrc; then
      sudo -u "${user}" ${bin} --reload || true
    fi
  '';
}
