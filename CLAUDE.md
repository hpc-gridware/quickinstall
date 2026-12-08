@AGENTS.md

## Claude Code notes

- Load the plugin from this checkout: `claude --plugin-dir .`, then
  `/reload-plugins` after edits. Check it with `claude plugin validate .`.
- Skill evals: each skill has `evals/evals.json` (skill-creator task evals,
  need Docker) and `evals/trigger-queries.json` (description trigger set for
  skill-creator's `run_eval` / `run_loop`; run them from a scratch directory
  with its own `.claude/`). The plugin regression suite is in `evals/` and
  runs with `claude plugin eval . --trust-plugin`; its Bash sandbox has no
  Docker, so it covers triggering and answers only.
