{
  lib,
  pkgs,
  ...
}: {
  home.packages = [pkgs.unstable.skills];

  # Install any skill in skills.txt that the skills lock does not have yet.
  home.activation.agentSkills = lib.hm.dag.entryAfter ["writeBoundary"] ''
    export PATH="${lib.makeBinPath [pkgs.unstable.skills pkgs.git pkgs.jq]}:$PATH"
    lock="''${XDG_STATE_HOME:+$XDG_STATE_HOME/skills}"
    lock="''${lock:-$HOME/.agents}/.skill-lock.json"
    while read -r source skill; do
      [[ -z $source || $source == \#* ]] && continue
      jq -e --arg s "$skill" '.skills[$s]' "$lock" >/dev/null 2>&1 && continue
      run skills add "$source" --skill "$skill" -g -a claude-code -y </dev/null \
        || warnEcho "agent-skills: could not install $skill from $source"
    done < ${./skills.txt}
  '';
}
