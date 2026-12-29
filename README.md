# bb-bash (bbb)

> **Bitbucket Cloud CLI built for AI coding agents** — single-file bash with zero-config repo auto-detect, inline PR review, and native low-context Claude Code and Codex integrations.

`bbb` (the binary) wraps the Bitbucket Cloud REST API 2.0 so you and your AI agent can drive PR review, inline comments, approve, decline, merge, and create — all from chat or terminal, without leaving your editor. `cd` into any Bitbucket-Cloud-backed repo and run `bbb pr list` — workspace/repo are auto-detected from `git remote`, no per-project setup. No build step, no package manager: one bash script, two dependencies (`curl`, `jq`).

The native presets install compact always-on guidance and a shared lazy skill for Claude Code or Codex. Backward-compatible `CLAUDE.md` / `AGENTS.md` and granular artifact options remain available. See [For AI agents](#for-ai-agents).

## Install

```bash
curl --proto '=https' --tlsv1.2 -fsSL \
    https://raw.githubusercontent.com/restarter/bb-bash/main/scripts/install.sh | bash
```

Re-run the same command to update; your `.env` is never touched.

Manual install, env-var overrides, and security-inspection one-liner: see [docs/installation.md](docs/installation.md).

## Setup

### 1. Create a Bitbucket API token

Go to https://id.atlassian.com/manage-profile/security/api-tokens. Required scopes:

- `read:repository:bitbucket`
- `read:pullrequest:bitbucket`
- `write:pullrequest:bitbucket`
- `read:pipeline:bitbucket` — *optional; `bbb pr checks` omits its Pipelines section gracefully without it, but `bbb pr logs` and the `bbb pipeline` commands require it*
- `write:pipeline:bitbucket` — *optional; only for `bbb pipeline run` and `bbb pipeline stop`*

### 2. Configure credentials

Edit `~/.local/share/bb-bash/.env`:

```bash
BB_BASH_EMAIL="you@example.com"
BB_BASH_TOKEN="<api-token>"
```

Workspace/repo are [auto-detected](#how-auto-detect-works) from `git remote`. Outside a git repo (or in one without a Bitbucket remote) set `BB_BASH_WORKSPACE` + `BB_BASH_REPO`; they do not override a detected remote. `BB_BASH_REMOTE=<name>` picks a specific remote.

## For AI agents

Choose an independently usable always-on instruction, the lazy `bbb` skill, or both. The rule/snippet is ideal when you want “review this PR” to work without ceremony in selected Bitbucket projects. Skill-only installation keeps ordinary sessions clean and activates from Bitbucket context or explicitly as `/bbb` in Claude Code and `$bbb` in Codex.

### Flags

| Flag | Purpose |
|---|---|
| `--claude-code` | Claude Code preset: self-contained rule + self-contained skill |
| `--codex` | Recommended Codex preset: managed `AGENTS.md` section + lazy skill |
| `--codex-skill` | Install only the Codex-native `bbb` skill |
| `--rule` / `--skill` / `--claude` / `--agents` | Granular instruction-only or Claude skill-only selectors |
| `--global` | Install the selected integration in user scope instead of project scope |
| `--dry-run` | Preview the writes without touching disk |
| `--force` | Refresh existing standalone files and migrate a trailing legacy unmarked section; managed sections otherwise update in place |

Pin to a release tag for reproducibility: `BB_BASH_REF=v0.7.0 bbb install-agent ...`. Full flag reference: [docs/commands.md#install-agent](docs/commands.md#install-agent).

### Examples

```bash
bbb install-agent --claude-code             # project Claude rule + skill
bbb install-agent --claude-code --global    # user Claude rule + skill
bbb install-agent --codex                   # project AGENTS section + skill
bbb install-agent --codex --global          # user Codex AGENTS section + skill
bbb install-agent --codex-skill --global    # clean-context Codex skill only
bbb install-agent --codex --global --dry-run
```

### What ships out of the box

Every artifact contains the safe review workflow, comment-formatting rules, authorization boundary, and post-write readback. They intentionally duplicate these critical rules so any one installation mode works on its own. Syntax stays out of the copies and comes from `bbb help <command>`.

| Type | Project install | Global (`--global`) | Loading | Best for |
|---|---|---|---|---|
| `CLAUDE.md` | `./CLAUDE.md` | `~/.claude/CLAUDE.md` | every turn | Claude / Cursor / Copilot via `CLAUDE.md` |
| Codex `AGENTS.md` section | `./AGENTS.md` | `${CODEX_HOME:-$HOME/.codex}/AGENTS.md`* | every turn | self-contained workflow |
| Rule | `./.claude/rules/bb-bash-rule.md` | `~/.claude/rules/bb-bash-rule.md` | session start | self-contained workflow |
| Claude `bbb` skill | `./.claude/skills/bbb/SKILL.md` | `~/.claude/skills/bbb/SKILL.md` | on-demand | automatic activation or `/bbb` |
| Codex `bbb` skill | `./.agents/skills/bbb/SKILL.md` | `$HOME/.agents/skills/bbb/SKILL.md` | on-demand | automatic activation or `$bbb` |

\* If the Codex root contains a non-empty `AGENTS.override.md`, the global managed section goes there instead. `CODEX_HOME` affects the instruction location; the global skill always stays under `$HOME/.agents/skills/`.

Browse the artifact sources directly: [`docs/agents/`](docs/agents/) ([README](docs/agents/README.md)).

### Then ask your agent things like

- "Review PR #42 — leave inline comments on anything risky, then summarize."
- "List open PRs by alice."
- "Approve PR #12 and merge with `--squash --delete-branch`."
- "Reply to comment 753926626 on PR #42 with: 'Good catch, fixed.'"

Mentioning Bitbucket work can activate the lazy skill implicitly. Use `/bbb` in Claude Code or `$bbb` in Codex for explicit activation. Run `bbb help <command>` for authoritative syntax.

## Commands

```bash
# From inside any bitbucket.org repo:
bbb pr list                              # open PRs (default)
bbb pr list --state=merged --author=alice
bbb pr list --branch=feature/login --state=all   # every PR of one branch
bbb pr show 42                           # details + who reviewed and how
bbb pr diff 42 --stat                    # size only, no full diff fetched
bbb pr diff 42
bbb pr checks 42                         # CI + pipelines status
bbb pr logs 42                           # log of the newest pipeline for this PR
bbb pipeline log 137                     # log by pipeline build number
bbb pipeline list --branch=dev           # recent pipelines
bbb pipeline show 137                    # state, steps, durations
bbb pipeline stop 137                    # stop a running pipeline
bbb pipeline run full-tests --branch=dev --var=TARGET=dev   # start a custom: pipeline (--dry-run: print the request only)
bbb pr comments 42                       # all general + inline comments, newest first

bbb pr comment 42 "general comment"
bbb pr inline 42 src/auth.ts 30 "consider extracting"
bbb pr inline --old 42 src/auth.ts 10 "this was important"
bbb pr reply 42 753926626 "Good point, fixed"
bbb pr edit-comment 42 753926626 "Updated text"
bbb pr delete-comment 42 753926626
bbb pr resolve 42 753926626              # resolve the thread (top-level comment id)
bbb pr unresolve 42 753926626            # reopen it

bbb pr approve 42                        # single
bbb pr approve 42 43 44                  # batch
bbb pr request-changes 42                # Changes Requested, PR stays open
bbb pr unrequest-changes 42              # withdraw it once fixes land
bbb pr decline 99 100                    # batch close-without-merge (destructive)
bbb pr merge 42 --squash --delete-branch

bbb pr draft 42                          # mark as draft (state stays OPEN)
bbb pr ready 42                          # mark ready for review

bbb pr create main "Title" "Description"
bbb pr create main "Title" "Desc" --draft   # open it as a draft
bbb pr create main "Title" --reviewers=@default   # with the repo's default reviewers
bbb pr update 42 --title="New title"
bbb pr update 42 --description-file=desc.md   # fails on a missing/empty file; --clear-description clears
bbb pr update 42 --destination=main       # retarget after the base PR merged
bbb pr update 42 --reviewers=@default,<uuid>   # uuids / account_ids, full replacement
bbb pr open 42                           # opens in browser

bbb raw "/pullrequests"
bbb raw --text "/pipelines/%7B...%7D/steps/%7B...%7D/log"   # plain text, no jq
bbb raw --output=app.zip "/downloads/app.zip"              # binary-safe; refuses to overwrite without --force
bbb raw-post "/pullrequests/42/comments" '{"content":{"raw":"test"}}'
bbb raw-put "/pullrequests/42" '{"title":"t","destination":{"branch":{"name":"main"}}}'
bbb raw-delete "/pullrequests/42/comments/99"               # non-zero exit on failure
```

Full command reference: [docs/commands.md](docs/commands.md).

## Inline comments

Two modes depending on which side of the diff you're commenting on:

| Command | `inline` field | Use case |
|---------|---------------|----------|
| `bbb pr inline <id> <path> <line> <text>` | `"to": <line>` | new / modified code |
| `bbb pr inline --old <id> <path> <line> <text>` | `"from": <line>` | deleted / old code |

Line numbers are real file line numbers, not diff line numbers.

## How auto-detect works

`bbb` resolves workspace/repo per invocation. See [docs/design.md](docs/design.md) for the authoritative precedence chain. tl;dr:

- Inside a git repo with a `bitbucket.org` or `ssh.bitbucket.org` remote → workspace/repo derived from `origin` (or first matching remote).
- Outside a git repo, or in a repo with no Bitbucket remote → set env vars (they are a fallback; a detected remote wins):

  ```bash
  BB_BASH_WORKSPACE=mycompany BB_BASH_REPO=myproject bbb pr list
  ```

- Override which remote auto-detect uses:

  ```bash
  BB_BASH_REMOTE=bb bbb pr list    # use 'bb' remote instead of 'origin'
  ```

## Limitations

- **Bitbucket Cloud only** — no Bitbucket Server / Data Center.
- **No pending / draft comments** — Bitbucket's "Start review" batching is web-UI only; the API publishes every comment immediately.
- **`pr list --reviewer=<user>` not supported** — Bitbucket BBQL doesn't expose `reviewers.username` filtering. Workaround: pipe `bbb pr list` through `jq`. Tracked in `bb-bash-oja`.
- **Reviewers are uuids or account_ids** — Bitbucket Cloud refuses usernames, so `--reviewers` takes a uuid, an `account_id` or `@default`, never a name.

## Authentication

Basic Auth with `email:api-token` (Bitbucket required this format since Sept 2025; old App Passwords disabled June 2026).

## Security

`bbb` sources `.env` directly, so shell metacharacters in values **execute on every invocation**. Keep `.env` to plain `KEY=value` lines — no backticks, no `$(...)`, no unmatched quotes. Switching to a safe parser is tracked as a follow-up.

For inspecting `install.sh` before running it, see [docs/installation.md#security-inspection](docs/installation.md#security-inspection).

## API reference

- Bitbucket REST API: https://developer.atlassian.com/cloud/bitbucket/rest/
- Pull Requests endpoint: https://developer.atlassian.com/cloud/bitbucket/rest/api-group-pullrequests/

## Contributing

See [docs/contributing.md](docs/contributing.md).

## Changelog

See [CHANGELOG.md](CHANGELOG.md).
