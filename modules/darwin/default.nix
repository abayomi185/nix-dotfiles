{
  apps = import ./apps;

  brews = import ./brews;

  casks = import ./casks;

  desktop = import ./desktop;

  homebrew = import ./homebrew.nix;

  mas = import ./mas;

  linux-builder = import ./linux-builder.nix;

  spotlight = import ./spotlight.nix;
}
