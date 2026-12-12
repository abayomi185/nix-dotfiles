# Agent skills

The [`skills`](https://github.com/vercel-labs/skills) CLI (from nixpkgs) owns
all skills. It keeps them in `~/.agents/skills`, links them into
`~/.claude/skills` and records them in `~/.agents/.skill-lock.json`.

`skills.txt` lists the skills every machine should have. On switch, any
missing from the lock are installed with `skills add`. My own skills live in
[abayomi185/skills](https://github.com/abayomi185/skills) and, when personal,
[abayomi185/private-skills](https://github.com/abayomi185/private-skills).

## Recurring tasks

| Task | Do |
| --- | --- |
| Add a skill | `skills add <source> --skill <skill> -g -a claude-code`, then add `<source> <skill>` to `skills.txt` |
| Update skills | `skills update -g` |
| Remove a skill | `skills remove -g <skill>` and delete its line from `skills.txt` |
