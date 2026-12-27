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
    outputs.darwinModules.casks.autodesk-fusion
    outputs.darwinModules.casks.calibre
    outputs.darwinModules.casks.chatgpt
    outputs.darwinModules.casks.coconutbattery
    outputs.darwinModules.casks.etcher
    outputs.darwinModules.casks.firefox
    outputs.darwinModules.casks.freecad
    outputs.darwinModules.casks.ghostty
    outputs.darwinModules.casks.handy
    outputs.darwinModules.casks.iina
    outputs.darwinModules.casks.karabiner-elements
    outputs.darwinModules.casks.kicad
    outputs.darwinModules.casks.macs-fan-control
    outputs.darwinModules.casks.obs
    outputs.darwinModules.casks.obsidian
    outputs.darwinModules.casks.ocenaudio
    outputs.darwinModules.casks.orbstack
    outputs.darwinModules.casks.orcaslicer-nightly
    outputs.darwinModules.casks.raycast
    outputs.darwinModules.casks.spotify
    outputs.darwinModules.casks.sublime-text
    outputs.darwinModules.casks.t3-code-nightly
    outputs.darwinModules.casks.xcodes-app
    outputs.darwinModules.casks.zen

    # Mas - See ../../modules/darwin/mas/default.nix
    outputs.darwinModules.mas.coreApps
    outputs.darwinModules.mas.devApps
    outputs.darwinModules.mas.networkingApps
    outputs.darwinModules.mas.otherApps
    outputs.darwinModules.mas.productivityApps
    outputs.darwinModules.mas.socialApps
    outputs.darwinModules.mas.utilitiesApps
    (outputs.darwinModules.mas.unindexed {
      pApps = {
        AppleRemoteDesktop = 409907375;
        Astrysk = 6450632377;
        Duolingo = 570060128;
        KitForAffinity = 1479290703;
        LogicPro = 634148309;
        Overcast = 888422857;
        PixelmatorPro = 6746662575;
        Reeder = 1529448980;
      };
    })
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
    "mas"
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

  # Temporary Cask installs until moved to modules
  homebrew.casks = [
    "audacity"
    "claude"
    "claude-code@latest"
    "db-browser-for-sqlite"
    "lunar"
    "majd/repo/ipatool"
    "openlogi"
    "stats"
    "timemachineeditor"
    "wezterm"
  ];

  # NOTE: cleanup also uninstalls App Store apps that are not declared
  homebrew.masApps = {
    "5GUIs" = 1534164621;
    Accelerate = 1459809092;
    AdGuardForSafari = 1440147259;
    BetterJSON = 1511935951;
    Bitwarden = 1352778147;
    BlackmagicDiskSpeedTest = 425264550;
    Cuprum = 1088670425;
    DevCleaner = 1388020431;
    Discovery = 1381004916;
    Downlink = 1454269192;
    GarageBand = 682658836;
    Goodnotes = 1444383602;
    HiddenBar = 1452453066;
    Hype4 = 1460330618;
    iMovie = 408981434;
    JSONPeep = 1458969831;
    MQTTExplorer = 1455214828;
    NetSpot = 514951692;
    SanFransymbols = 1504761986;
    SkySafari6 = 1360338598;
    Telegram = 747648890;
    TestFlight = 899247664;
    TheUnarchiver = 425424353;
    Userscripts = 1463298887;
    Vimari = 1480933944;
    WiFiExplorerLite = 1408727408;
    XnConvert = 436203431;
  };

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
