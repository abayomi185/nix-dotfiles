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
    outputs.homeManagerModules.dev.github
    outputs.homeManagerModules.dev.nodejs
    outputs.homeManagerModules.dev.uv

    # Shell - See ../../modules/home-manager/shell/default.nix
    outputs.homeManagerModules.shell.git
    outputs.homeManagerModules.shell.zsh
  ];

  # git signs in to GitHub with gh's token over HTTPS, so there is no SSH key.
  # Not programs.gh: its read-only config.yml makes `gh auth login` fail. The `!`
  # is how gh recognises itself, so it does not try to edit the git config.
  programs.git.settings = {
    credential."https://github.com".helper = ["" "!${pkgs.gh}/bin/gh auth git-credential"];
    url."https://github.com/".insteadOf = [
      "git@github.com:"
      "ssh://git@github.com/"
    ];
  };

  home.packages = with pkgs; [
    unstable.claude-code
    unstable.codex
  ];

  home.stateVersion = "26.11";
}
