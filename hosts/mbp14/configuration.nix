{
  inputs,
  outputs,
  pkgs,
  ...
}: {
  imports = [
    # Darwin Apps - See ../../modules/darwin/apps/default.nix
    # outputs.darwinModules.apps.karabiner-elements

    # Darwin Desktop - See ../../modules/darwin/desktop/default.nix
    outputs.darwinModules.desktop.skhd
    # outputs.darwinModules.desktop.spacebar
    outputs.darwinModules.desktop.yabai

    # Nitora brightness daemon
    inputs.nitora.darwinModules.default

    # Homebrew - See ./brew.nix
    ./homebrew.nix

    # Defaults - See ./system.nix
    ./system.nix

    # Spotlight exclusions - See ../../modules/darwin/spotlight.nix
    outputs.darwinModules.spotlight
  ];

  # Use a custom configuration.nix location.
  # $ darwin-rebuild switch -I darwin-config=$HOME/.config/nixpkgs/darwin/configuration.nix
  # environment.darwinConfig = "$HOME/.config/nixpkgs/darwin/configuration.nix";

  # nix.package = pkgs.nix;

  nix.gc = {
    automatic = true;
    options = "--delete-older-than 30d";
  };

  # Deduplicate and optimize nix store
  nix.optimise.automatic = true;

  # aarch64-linux builder VM (e.g. Pi SD images) at native speed.
  nix.linux-builder = {
    enable = true;
    # Wiped on restart; the VM is scratch space.
    ephemeral = true;
    maxJobs = 8;
    # Changing this needs a running builder: enable with defaults first.
    config.virtualisation = {
      cores = 8;
      darwin-builder = {
        memorySize = 16 * 1024;
        diskSize = 80 * 1024;
      };
    };
  };

  nix.settings = {
    # Enable flakes and new 'nix' command
    experimental-features = ["nix-command" "flakes"];
    trusted-users = ["yomi"]; # For devenv/cachix
  };

  nixpkgs = {
    # NOTE: config.allowUnfree is set in flake.nix via nixpkgs.pkgs;
    # nixpkgs.config is ignored when nixpkgs.pkgs is set
    overlays = [
      # Add overlays your own flake exports (from overlays and pkgs dir):
      outputs.overlays.stable-packages
      # outputs.overlays.unstable-packages
    ];
  };

  # Define a user account
  system.primaryUser = "yomi"; # Required for darwin
  users.users = {
    yomi = {
      home = "/Users/yomi";
      shell = "${pkgs.zsh}/bin/zsh";

      openssh.authorizedKeys.keys = [
        # TODO: Add your SSH public key(s) here, if you plan on using SSH to connect
      ];

      packages = with pkgs; [
        # NOTE: Packages are installed via home-manager
        home-manager
        # firefox
        # thunderbird
      ];
    };
  };

  # $ nix-env -qaP | grep wget
  environment.systemPackages = with pkgs; [
    # inputs.wezterm.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  # Creates global /etc/zshrc that loads the nix-darwin environment
  programs.zsh.enable = true; # Important!

  # Nitora XDR/EDR brightness control
  programs.nitora = {
    enable = true;
    autoActivate = true;
  };

  # Add ability to used TouchID for sudo authentication
  security.pam.services.sudo_local.touchIdAuth = true;

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = 5;
}
