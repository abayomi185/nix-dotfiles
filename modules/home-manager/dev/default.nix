{
  agent-skills = import ./agent-skills;
  bun = import ./bun.nix;
  cargo-bins = import ./cargo-bins.nix;
  cloudflare = import ./cloudflare.nix;
  devenv = import ./devenv.nix;
  github = import ./github.nix;
  go = import ./go.nix;
  kubectl = import ./kubectl.nix;
  llama-cpp = import ./llama-cpp.nix;
  llama-swap = import ./llama-swap.nix;
  lua = import ./lua.nix;
  markdown = import ./markdown.nix;
  nodejs = import ./nodejs.nix;
  ollama = import ./ollama.nix;
  oh-my-pi = import ./oh-my-pi;
  opencode = import ./opencode;
  python = import ./python.nix;
  rust = import ./rust.nix;
  turso = import ./turso.nix;
  uv = import ./uv.nix;
  xcodes = import ./xcodes.nix; # For managing Xcode versions
  zig = import ./zig.nix;
}
