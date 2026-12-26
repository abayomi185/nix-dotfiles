{
  inputs,
  config,
  outputs,
  pkgs,
  ...
}: let
  userName = "yomi";
  homeDirectory = "/Users/${userName}";
in {
  imports = [
    # Apps - See ../../modules/home-manager/apps/default.nix
    outputs.homeManagerModules.apps.bat
    outputs.homeManagerModules.apps.discord
    outputs.homeManagerModules.apps.hass-cli
    outputs.homeManagerModules.apps.helix
    outputs.homeManagerModules.apps.jq
    outputs.homeManagerModules.apps.k9s
    outputs.homeManagerModules.apps.karabiner-elements
    outputs.homeManagerModules.apps.neovim-unstable
    # outputs.homeManagerModules.apps.openscad
    outputs.homeManagerModules.apps.ripgrep
    outputs.homeManagerModules.apps.tree
    outputs.homeManagerModules.apps.vscode

    # Dev - See ../../modules/home-manager/dev/default.nix
    outputs.homeManagerModules.dev.agent-skills
    outputs.homeManagerModules.dev.oh-my-pi
    outputs.homeManagerModules.dev.cargo-bins
    outputs.homeManagerModules.dev.cloudflare
    outputs.homeManagerModules.dev.devenv
    outputs.homeManagerModules.dev.github
    outputs.homeManagerModules.dev.go
    outputs.homeManagerModules.dev.kubectl
    outputs.homeManagerModules.dev.llama-cpp
    outputs.homeManagerModules.dev.markdown
    outputs.homeManagerModules.dev.nodejs
    # outputs.homeManagerModules.dev.opencode
    # outputs.homeManagerModules.dev.python
    outputs.homeManagerModules.dev.rust
    outputs.homeManagerModules.dev.turso
    outputs.homeManagerModules.dev.uv
    outputs.homeManagerModules.dev.zig

    # Monitoring - See ../../modules/home-manager/monitoring/default.nix
    outputs.homeManagerModules.monitoring.btop
    # outputs.homeManagerModules.monitoring.ncdu

    # Music - See ../../modules/home-manager/music/default.nix
    # outputs.homeManagerModules.music.spotify

    # Networking - See ../../modules/home-manager/networking/default.nix
    (outputs.homeManagerModules.networking.wireguard {pPeer = "mbp14";})

    # Shell - See ../../modules/home-manager/shell/default.nix
    outputs.homeManagerModules.shell.fzf
    outputs.homeManagerModules.shell.git
    outputs.homeManagerModules.shell.starship
    outputs.homeManagerModules.shell.zsh
    outputs.homeManagerModules.shell.zoxide

    # Terminal - See ../../modules/home-manager/terminal/default.nix
    outputs.homeManagerModules.terminal.wezterm
    outputs.homeManagerModules.terminal.zellij

    # Utils - See ../../modules/home-manager/utils/default.nix
    outputs.homeManagerModules.utils.age
    outputs.homeManagerModules.utils.exiftool
    outputs.homeManagerModules.utils.pulseview
    outputs.homeManagerModules.utils.ranger
    outputs.homeManagerModules.utils.sops
    outputs.homeManagerModules.utils.ssh-to-age

    # ZSH (custom) - See ./zsh.nix
    ./zsh.nix
  ];

  nixpkgs = {
    overlays = [
      outputs.overlays.additions
      outputs.overlays.applications
      outputs.overlays.unstable-packages
    ];

    config = {
      # Disable if you don't want unfree packages
      allowUnfree = true;
      # Workaround for https://github.com/nix-community/home-manager/issues/2942
      allowUnfreePredicate = _: true;
    };
  };

  home.packages = [
    pkgs.nixVersions.nix_2_34
  ];

  # Override wezterm package to use the latest from the flake input
  # Using lib.mkForce to ensure this override takes precedence
  # programs.wezterm.package = lib.mkForce inputs.wezterm.packages.${pkgs.system}.default;

  home = {
    username = userName;
    inherit homeDirectory;
  };

  sops = {
    age.sshKeyPaths = ["${config.home.homeDirectory}/.ssh/id_ed25519"];
    defaultSopsFile = "${inputs.nix-secrets}/hosts/mbp14/secrets.enc.yaml";
  };

  # Enable home-manager
  programs.home-manager.enable = true;

  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  home.stateVersion = "26.05";
}
