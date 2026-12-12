{
  lib,
  pkgs,
  ...
}: {
  # Install any skill in skills.txt that the npx skills lock does not have yet.
  home.activation.agentSkills = lib.hm.dag.entryAfter ["writeBoundary"] ''
    export PATH="${lib.makeBinPath [pkgs.nodejs_22 pkgs.git pkgs.jq]}:$PATH"
    lock="''${XDG_STATE_HOME:+$XDG_STATE_HOME/skills}"
    lock="''${lock:-$HOME/.agents}/.skill-lock.json"
    while read -r source skill; do
      [[ -z $source || $source == \#* ]] && continue
      jq -e --arg s "$skill" '.skills[$s]' "$lock" >/dev/null 2>&1 && continue
      run npx -y skills add "$source" --skill "$skill" -g -a claude-code -y \
        || warnEcho "agent-skills: could not install $skill from $source"
    done < ${./skills.txt}
  '';
}
