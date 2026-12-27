{outputs, ...}: {
  imports = [
    # Add main homebrew module
    outputs.darwinModules.homebrew

    # Brews - See ../../modules/darwin/brews/default.nix
    outputs.darwinModules.brews.group_awsDev
    outputs.darwinModules.brews.group_mobileDev
    outputs.darwinModules.brews.hf
    outputs.darwinModules.brews.imagemagick
    outputs.darwinModules.brews.omlx

    # Casks - See ../../modules/darwin/casks/default.nix
    outputs.darwinModules.casks.affinity
    outputs.darwinModules.casks.audacity
    outputs.darwinModules.casks.autodesk-fusion
    outputs.darwinModules.casks.calibre
    outputs.darwinModules.casks.chatgpt
    outputs.darwinModules.casks.claude
    outputs.darwinModules.casks.claude-code
    outputs.darwinModules.casks.coconutbattery
    outputs.darwinModules.casks.db-browser-for-sqlite
    outputs.darwinModules.casks.etcher
    outputs.darwinModules.casks.firefox
    outputs.darwinModules.casks.freecad
    outputs.darwinModules.casks.ghostty
    outputs.darwinModules.casks.handy
    outputs.darwinModules.casks.home-assistant
    outputs.darwinModules.casks.iina
    outputs.darwinModules.casks.ipatool
    outputs.darwinModules.casks.karabiner-elements
    outputs.darwinModules.casks.kicad
    outputs.darwinModules.casks.lunar
    outputs.darwinModules.casks.macs-fan-control
    outputs.darwinModules.casks.mactracker
    outputs.darwinModules.casks.obs
    outputs.darwinModules.casks.obsidian
    outputs.darwinModules.casks.ocenaudio
    outputs.darwinModules.casks.openlogi
    outputs.darwinModules.casks.orbstack
    outputs.darwinModules.casks.orcaslicer-nightly
    outputs.darwinModules.casks.raycast
    outputs.darwinModules.casks.spotify
    outputs.darwinModules.casks.stats
    outputs.darwinModules.casks.sublime-text
    outputs.darwinModules.casks.t3-code-nightly
    outputs.darwinModules.casks.the-unarchiver
    outputs.darwinModules.casks.timemachineeditor
    outputs.darwinModules.casks.wezterm
    outputs.darwinModules.casks.xcodes-app
    outputs.darwinModules.casks.xnconvert
    outputs.darwinModules.casks.zen
  ];

  homebrew.brews = [
    "antigen"
    "aria2"
    "cbonsai"
    "cmatrix"
    "fluxcd/tap/flux"
    "fnm" # Used in ./zsh.nix
    "gdu"
    "glow"
    "gnupg"
    "go"
    "helix"
    "helm"
    "iperf3"
    "kompose"
    "kustomize"
    "mosh"
    "ncdu"
    "open-ocd"
    "pandoc"
    "pnpm"
    "pre-commit"
    "rbenv" # Used in ./zsh.nix
    "rsync"
    "rust-analyzer"
    "rustup"
    "shairport-sync"
    "smartmontools"
    "socat"
    "speedtest-cli"
    "spotifyd"
    "swift-format"
    "swiftlint"
    "tmux"
    "tree-sitter"
    "virtualenv"
    "watchman"
    "wireshark"
    "yt-dlp"
    "zig"
  ];

  nix-homebrew = {
    enable = true;
    enableRosetta = true;
    user = "yomi";
    autoMigrate = true;
    extraEnv = {
      HOMEBREW_NO_ANALYTICS = "1";
    };
  };

  homebrew.onActivation.cleanup = "uninstall";
}
