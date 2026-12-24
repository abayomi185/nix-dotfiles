{
  outputs,
  pkgs,
  ...
}: {
  imports = [
    # Apps - See ../../modules/home-manager/apps/default.nix
    outputs.homeManagerModules.apps.bat
    outputs.homeManagerModules.apps.jq
    outputs.homeManagerModules.apps.ripgrep

    # Dev - See ../../modules/home-manager/dev/default.nix
    outputs.homeManagerModules.dev.agent-skills
    outputs.homeManagerModules.dev.nodejs

    # Shell - See ../../modules/home-manager/shell/default.nix
    outputs.homeManagerModules.shell.git
    outputs.homeManagerModules.shell.zsh
  ];

  # git signs in to GitHub with gh's token over HTTPS, so there is no SSH key.
  programs.gh.enable = true;
  programs.git.settings.url."https://github.com/".insteadOf = [
    "git@github.com:"
    "ssh://git@github.com/"
  ];

  home.packages = with pkgs; [
    unstable.claude-code
    unstable.codex
    uv
  ];

  home.stateVersion = "26.11";
}
