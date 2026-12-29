# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.0] - 2026-12-29

### Added
- `bbb pipeline stop <build#>` asks Bitbucket to stop a running pipeline and prints the state read back. A pipeline that has already finished is reported with a non-zero exit. Needs the `write:pipeline:bitbucket` scope (bb-bash-t0p).

## [0.6.0] - 2026-12-28

### Added
- `bbb pipeline run <name>` starts one `custom:` pipeline, with `--branch`, `--commit`, repeatable `--var=KEY=VALUE` and `--dry-run`. The request is sent once and never retried, the run is read back, and the last line is `build=<n>`. Needs the `write:pipeline:bitbucket` scope (bb-bash-fqh).
- `bbb pipeline list` and `bbb pipeline show <build#>` show recent pipelines and one pipeline's state, steps and durations (bb-bash-fqh).
- `bbb help pipeline` lists the pipeline commands (bb-bash-fqh).

## [0.5.0] - 2026-12-24

### Added
- `bbb pr resolve <pr_id> <comment_id>` and `bbb pr unresolve <pr_id> <comment_id>` resolve and reopen a comment thread. Both exit non-zero on failure (bb-bash-7qa).
- `bbb pr comments` marks the top-level comment of a resolved thread with `[resolved]` (bb-bash-7qa).

## [0.4.1] - 2026-12-06

### Added
- `bbb pr create --reviewers=<id>,...` opens a PR with its reviewers in one call (bb-bash-e6x).
- `--reviewers=@default` (on `pr create` and `pr update`) adds the repository's effective default reviewers, without the PR author (bb-bash-e6x).
- `bbb pr update --clear-reviewers` removes every reviewer on purpose (bb-bash-e6x).

### Fixed
- `bbb pr update --reviewers` always failed with HTTP 400 "Malformed reviewers list": it sent every value as a username, which Bitbucket Cloud refuses. Reviewers are now sent as `uuid` (braces added when missing) or `account_id`; any other value is refused before anything is sent, and the command fails when the PR's reviewers differ from the request (bb-bash-e6x).

### Changed
- **Breaking:** `--reviewers` no longer takes usernames (they never worked against Bitbucket Cloud), and an empty `--reviewers=` is refused instead of clearing the reviewers; use `--clear-reviewers` (bb-bash-e6x).

## [0.4.0] - 2026-12-04

### Added
- `bbb raw --output=<file> [--force]` writes the response bytes to a file, so binary downloads (Bitbucket Downloads) are saved intact instead of being corrupted by `--text`. The file appears only when the request succeeds, and an existing file is refused unless `--force` is given (bb-bash-9cb).
- `bbb pr list --branch=<name>` lists the pull requests of one source branch; with no explicit `--state` only OPEN is shown and a note on stderr says so (bb-bash-9cb).
- `bbb pr update --description-file=<path>` and `--clear-description` (bb-bash-9cb).

### Changed
- **Breaking:** `bbb pr update --description=` with an empty or whitespace-only value is refused instead of clearing the description; use `--clear-description`. A missing file in `--description="$(cat file)"` no longer wipes the description silently. A description flag may be given only once: `--description`, `--description-file` and `--clear-description` are mutually exclusive and none may repeat (bb-bash-9cb).
- `raw`, `raw-post`, `raw-put` and `raw-delete` add a missing leading `/` to the endpoint and refuse full URLs (`http://`, `https://`, `//`) (bb-bash-9cb).

### Fixed
- `bbb pr list --state=all` returned only OPEN pull requests; it now sends every state (bb-bash-bdr, bb-bash-9cb).
- Remotes with an explicit port (`ssh://git@bitbucket.org:22/ws/repo.git`, `https://...:443/...`) resolved to the wrong workspace/repo; scp-form remotes with a port-like prefix (`git@bitbucket.org:22/ws/repo.git`) are refused with a hint to use `ssh://` (bb-bash-9cb).
- README, docs/design.md, docs/commands.md and .env.example said `BB_BASH_WORKSPACE` / `BB_BASH_REPO` override the git remote; they are a fallback (bb-bash-9cb).

## [0.3.3] - 2026-11-30

### Added
- `bbb pr draft <id> [id ...]` / `bbb pr ready <id> [id ...]` — toggle a PR between draft and ready-for-review. Batch-capable, and idempotent: Bitbucket returns 200 when the flag already holds the value being set. Draft is a boolean on the PR rather than a state — a draft PR is `state=OPEN, draft=true` — so `pr list --state=open` still returns drafts and there is no `--state=draft`. (bb-bash-smx)
- `bbb pr create ... --draft` — open the new PR directly as a draft. The flag may appear anywhere after the title and is removed before the remaining arguments are joined into the description; it is rejected in the target or title position, so `bbb pr create main --draft` no longer creates a PR titled `--draft`. (bb-bash-smx)

### Changed
- `pr list` prints a `[draft]` marker after the state bracket for draft PRs, and `pr show` gained a `Draft:` line. The state bracket itself is unchanged, so anything parsing `[OPEN]` keeps working — but the `pr list` line is an output contract the AI artifacts point agents at, hence Changed rather than Added. (bb-bash-smx)
- `api_put` gained a `--soft` mode mirroring `api_post`, and `batch_action` now takes optional `--method` / `--body` (defaulting to `POST` and `{}`) plus a fatal arm for an unrecognized flag, which previously fell through into the label position. `pr approve`, `pr decline` and `pr request-changes` send exactly what they sent before — now pinned by a test, since nothing asserted a batch call's outbound method or body until now. (bb-bash-smx)

### Fixed
- Workspace/repo auto-detection now accepts remotes on `ssh.bitbucket.org` (for example `git@ssh.bitbucket.org:ws/repo.git`) alongside `bitbucket.org`. Previously they were skipped, and commands failed with "Cannot resolve Bitbucket workspace/repo" unless `BB_BASH_REMOTE` named the remote or the workspace/repo env vars were set. Look-alike hosts and every other subdomain are still skipped. Because these remotes are now detected, they are used instead of the `BB_BASH_WORKSPACE` / `BB_BASH_REPO` fallback; if you set those to target a different repository from such a checkout, run `bbb` outside the checkout or set `BB_BASH_REMOTE` to a remote for that repository. (bb-bash-pz2)

## [0.3.2] - 2026-08-25

### Added
- `bbb install-agent --claude-code` and `--codex` install native project/user instruction-and-skill pairs; `--codex-skill` installs only the Codex-native `$bbb` skill. Codex global instructions honor non-empty `AGENTS.override.md` precedence and `CODEX_HOME`, while the global skill always uses `$HOME/.agents/skills/bbb/`. Managed `AGENTS.md` / `CLAUDE.md` sections update in place without duplicating or overwriting unrelated content. Symlinks are refused rather than replaced, existing modes are preserved, and empty downloads cannot erase an artifact. (bb-bash-gz5)

### Changed
- Rule, managed snippet, and the renamed public `bbb` skill are independently usable. Each carries the complete safe PR workflow and the comment-writing conventions that prevent malformed Bitbucket Markdown and heredoc indentation/expansion errors; current syntax remains centralized in `bbb help <command>`. Existing granular installer flags remain available, and legacy `.../skills/bb-bash/` paths are reported without being silently deleted. (bb-bash-gz5)

### Fixed
- Paginated PR readers no longer silently stop at the first page. `pr comments` now fetches the complete conversation and renders comments newest-first across all pages; `pr list`, external statuses in `pr checks`, and pipeline steps also use the shared complete-pagination helper. Absolute `.next` URLs are restricted to the current repository, and `BB_BASH_MAX_PAGES` (default 100, max 1000) emits an explicit warning if its safety cap leaves more results. Intentionally bounded pipeline discovery and diffstat retain their existing scan/truncation notices. (bb-bash-z8f)

## [0.3.1] - 2026-08-06

### Added
- `bbb help` is now listed in its own output and documented in `docs/commands.md`. The AI artifacts point at it as the source of truth for what the installed binary accepts — they are copies dropped into a project by `install-agent` and go stale when `bbb` is upgraded — so the command being absent from its own help was a hole in that story. (bb-bash-4sy)
- `test/test_agent_artifacts.bats` — parses the command surface out of the router and fails when a command is missing from any AI artifact, when an artifact teaches a command the router does not define, or when `usage()` omits one. `CLAUDE.md` step 7 already required artifact parity; nothing checked it. Also adds `docs/releasing.md`, which previously lived only in whoever cut the last release. (bb-bash-4sy)

### Fixed
- `bbb -h` and `bbb --help` printed the usage text but exited **1**, because the router had no arm for them and they fell through to the unknown-command path — indistinguishable from `bbb --hepl` to a caller under `set -e`. The auth short-circuit already treated them as help; only the router arm was missing. (bb-bash-4sy)

### Changed
- CI discovers its bats files instead of listing them by name. The hand-written list had silently dropped `test/test_install_agent.bats` — 22 tests that had never run in CI — and would have dropped every future suite the same way. (bb-bash-4sy)
- The AI artifacts (`bb-bash-rule.md`, `bb-bash-snippet.md`, `bb-bash-skill/SKILL.md`) now all carry the raw escape hatches (`raw`, `raw-post`, `raw-put`, `raw-delete`) and a pointer to `bbb help`. `docs/agents/README.md` promises each artifact is self-contained, but `rule` and `snippet` had never listed any `raw` verb — an agent reading either had no way to reach an endpoint without a wrapper. The `bbb help` line matters for a different reason: `install-agent` drops a **copy** into a project, so a reader whose `bbb` was upgraded since had nothing telling them their list might be older than the binary. (bb-bash-4sy)

## [0.3.0] - 2026-08-05

### Added
- `bbb pr update <id> --destination=<branch>` — retarget a PR's destination branch. Stacked PRs are a normal flow: PR #2 targets PR #1's branch, and once PR #1 merges, PR #2 has to be pointed at the real base or it merges somewhere that no longer receives commits. There was no native way to do it, so the workaround was a bare `curl` with the token on the command line. Bitbucket rejects a destination-only body, so the command reads the current title back and sends both — only the title, never the whole fetched object. Passing `--title` alongside skips the extra request. Verified live that unsent fields survive: description, assigned reviewers and participant approval states all come through a retarget untouched. (bb-bash-h5q)
- `bbb raw-put <endpoint> <json>` and `bbb raw-delete <endpoint>` — the escape hatch was one-directional: `raw` was GET, `raw-post` was POST, and everything Bitbucket does over PUT or DELETE was unreachable from `bbb` even though `api_put` and `api_delete` were already there. That is what pushed the `--destination` workaround out to a bare `curl` with the token on the command line. Four verbs rather than one `raw --method=`, because `api_delete` returns a status while `api_put` returns a body and a single command would have had to hide that behind an internal branch. `raw-delete` exits non-zero on failure — unlike `pr delete-comment`, which prints "Failed …" and exits 0 — so a `set -e` script or an exit-status check can see it. (bb-bash-h5q)
- `bbb pr diff <id> --stat` — file count and +/- without downloading the diff to count it. Reads `/diffstat`, which `pr show` was already using, so the full diff body is never fetched. (bb-bash-h5q)
- `bbb pr show` now reports review state — assigned reviewers with each one's verdict, who requested changes, and separately anyone who approved without being assigned. This is the read side of `approve` / `request-changes` / `unrequest-changes` / `decline`: those four could set a state that no `bbb` command could read back, so "has anyone looked at this yet" was unanswerable from the CLI. Costs no extra request — `participants[]` rides the PR object already fetched. Assigned and unassigned are reported separately on purpose: Bitbucket files anyone who acts without being assigned under `PARTICIPANT`, so an assigned-only view would claim "no reviewers" on an already-approved PR. (bb-bash-h5q)
- `bbb pr request-changes <id> [id ...]` — mark a PR as **Changes Requested**, the normal non-destructive review outcome. The PR stays OPEN; only the caller's participant state changes. Previously the only native review verbs were `approve` and `decline`, and `decline` closes the PR — so recording "needs work" meant dropping to raw REST. Batch-capable like `approve`. (bb-bash-c6j)
- `bbb pr unrequest-changes <id> [id ...]` — withdraw a Changes Requested mark once the author has pushed fixes. Batch-capable. (bb-bash-c6j)

### Fixed
- `pr show` silently lost files from the "Changed files" list on wide PRs. It fetched `/diffstat` with no `pagelen`, so anything past the endpoint's default page simply vanished with no indication. Now requests `pagelen=100` (Bitbucket's cap) and prints a truncation notice when even that is not enough. The same rendering now backs `pr diff --stat`, where a quietly short list would be a wrong *count* — hence `100+` rather than a flat `100`. (bb-bash-h5q)
- Batch commands (`pr approve`, `pr decline`, `pr request-changes`) no longer report a network failure as success. `api_post`'s transport `die` fires inside `batch_action`'s command substitution, so it killed only the subshell: a dead network printed `error:` with no message for every id and the batch still exited `0`. The empty body is now caught and the batch aborts loudly. Same bug class as the `api_get` fix in 0.2.2, in the `api_post` path. An error body carrying an empty message string also no longer prints a blank reason — `jq`'s `//` falls through on null/false only. (bb-bash-c6j)
- `.env.example` pointed new users at a dead API-token URL (`bitbucket.org/account/settings/api-tokens/`, HTTP 404). Corrected to `id.atlassian.com/manage-profile/security/api-tokens`, matching the README, the snippet and `install.sh`. Since `install.sh` serves `.env.example` from the release tag, this reached everyone who installed. (bb-bash-63m)

## [0.2.3] - 2026-07-23

### Fixed
- `pr checks` / `pr logs` now match a PR pipeline by its PR id as well as its source branch. The PR-id arm used `target.pull_request.id`; the live API field is `target.pullrequest.id` (no underscore), so the arm was dead. It now works, which finds a PR even after its source branch is renamed and separates a live PR's pipelines from a declined PR's on the same branch. (bb-bash-g3s)

## [0.2.2] - 2026-07-23

### Fixed
- `pr checks` now finds **PR-triggered** pipelines. It filtered with `target.ref_name=<branch>`, but PR-triggered runs carry `target.source` and leave `target.ref_name` null, so no `ref_name` filter can ever match one. Pipelines are now fetched without that filter and matched client-side against both target shapes, then sorted locally rather than trusting the endpoint's `sort=` parameter. A tag sharing a branch's name is no longer reported as that branch's build. (bb-bash-48a)
- A network failure is no longer reported as "no pipelines". `api_get` and friends never checked `curl`'s exit status, and a DNS/TLS/connection error yields an empty `http_code` that slips past the `>= 400` gate — so a transport failure surfaced as a successful empty response. (bb-bash-48a)
- Pipeline step logs no longer abort on a step whose state is missing: the shared state normalizer is now total instead of raising a raw `jq` error. (bb-bash-48a)

### Added
- `bbb pr logs <id> [--step=N]` — print the log of the newest pipeline for a PR. Defaults to the first failed step (`FAILED`, `FAILURE` or `ERROR`), falling back to the last step when none failed. (bb-bash-48a)
- `bbb pipeline log <build#> [--step=N]` — the same, addressed by build number. The build number is verified against what the API answers with rather than assumed. (bb-bash-48a)
- `bbb raw --text <endpoint>` — plain-text passthrough for endpoints that don't return JSON, such as pipeline step logs. Without it the body goes through `jq`, which fails to parse and, under `pipefail`, leaves stdout empty. Plain `bbb raw` is unchanged. (bb-bash-48a)
- `BB_BASH_PIPELINE_SCAN` — how many recent pipelines are scanned for a match (default `20`, max `100`, which is Bitbucket's `pagelen` cap). When the window comes back full with no match, `pr checks` and `pr logs` say so instead of silently reporting no pipelines. (bb-bash-48a)

### Changed
- `pr checks` output now shows each pipeline's `selector.type` (`pull-requests` / `branches` / `custom`). (bb-bash-48a)
- The state normalizer is now a single shared jq prelude across PR statuses, pipelines and pipeline steps. As a side effect a `PAUSED` PR status would render as `stopped` rather than `paused` — no user-visible effect in practice, since Bitbucket's build-status API only emits `INPROGRESS`, `STOPPED`, `SUCCESSFUL` and `FAILED`. (bb-bash-48a)

## [0.2.1] - 2026-06-18

### Added
- All 3 AI artifacts (Rule / Snippet / Skill) gained a **blank-line-before-lists** convention: Python-Markdown on Bitbucket Cloud needs a blank line between a text line and a following list (or table/heading), otherwise the list renders as one run-on line. The API returns 201 and the raw source looks fine, so the break is invisible until the PR is opened — the single most common formatting bite. Skill carries a CORRECT/WRONG example; Rule and Snippet are terse. (bb-bash-8vy)

## [0.2.0] - 2026-05-28

### Changed (BREAKING — project rename)
- **Project renamed from `bb-api` to `bb-bash`.** The on-disk binary is now `bbb` (was `bb-api`). (bb-bash-on9)
- **All environment variables renamed** from `BB_API_*` to `BB_BASH_*` (13 vars: `BB_BASH_TOKEN`, `BB_BASH_EMAIL`, `BB_BASH_WORKSPACE`, `BB_BASH_REPO`, `BB_BASH_REMOTE`, `BB_BASH_REF`, `BB_BASH_USER_ONLY`, `BB_BASH_FORCE`, `BB_BASH_BATCH_DELAY`, `BB_BASH_TEST_LIVE`, `BB_BASH_TEST_WORKSPACE`, `BB_BASH_TEST_REPO`, `BB_BASH_SCRIPT`). (bb-bash-on9)
- **Data directory** moved from `~/.local/share/bb-api/` to `~/.local/share/bb-bash/`. (bb-bash-on9)
- **Agent integration artifacts renamed and regrouped under `docs/agents/`:** `docs/agents/bb-bash-rule.md`, `docs/agents/bb-bash-skill/SKILL.md`, `docs/agents/bb-bash-snippet.md` (dropped redundant "agent" prefix). Local install destinations unchanged: `.claude/rules/bb-bash-rule.md`, `.claude/skills/bb-bash/SKILL.md`. Section marker changed from `## Bitbucket via bb-api` to `## Bitbucket via bb-bash`. (bb-bash-on9, bb-bash-6ru)
- **GitHub repo renamed** to `restarter/bb-bash` (GitHub auto-redirects old URLs after the rename takes effect). (bb-bash-on9)
- Beads task ID namespace prefix renamed from `bb-api-` to `bb-bash-` (via `bd rename-prefix`); commit-scope convention is now `feat(bb-bash-XXX): ...`. Pre-existing git commits retain the old `bb-api-XXX` scope (immutable history); use `bd show bb-bash-XXX` to look up the same tasks.

### Added
- `docs/agents/bb-bash-rule.md` — drop-in Claude Code rule (`.claude/rules/bb-bash-rule.md`) so AI agents auto-discover bb-bash as the canonical Bitbucket-PR tool. Short, always-on hint. (bb-bash-k9i)
- `docs/agents/bb-bash-skill/SKILL.md` — drop-in Claude Code skill (`.claude/skills/bb-bash/SKILL.md`) with full command reference + review/respond/cleanup workflows. Lazy-loaded — zero context cost until invoked. (bb-bash-k9i)
- `bbb install-agent` subcommand — drops AI-agent integration artifacts into `$PWD` with combinable flags (`--rule`, `--skill`, `--claude`, `--agents`). Interactive prompt when no flag is given. `--dry-run` previews without writing; `--force` overwrites/re-appends. `BB_BASH_REF` env var pins the ref (default `main`). Top-level guard skips auth/repo resolution for this subcommand so it runs without `.env` or outside a Bitbucket repo. (bb-bash-k9i)
- `docs/agents/bb-bash-snippet.md` — clean, no-wrapper version of the bb-bash CLAUDE.md section. Used by `install-agent --claude` / `--agents` as the canonical source. (bb-bash-k9i)
- `docs/agents/README.md` — overview of all four integration artifacts (one-page menu, "pick any one — each is self-contained"). (bb-bash-6ru)
- `docs/installation.md` — installer details (env-var overrides, manual install, security inspection) extracted from README. (bb-bash-6ru)
- `bbb install-agent --global` — installs artifacts into user-global Claude Code config (`$HOME/.claude/`) for cross-project availability. Supports `--rule`, `--skill`, `--claude`. `--agents` is intentionally blocked (no widely-adopted global `AGENTS.md` path). Requires explicit selector (no interactive in global mode). Includes a `mkdir -p` fix in `_install_agent_md_section` so a fresh `~/.claude/` is created on first run. Five new bats tests pin both validation gates and the three working destinations under an isolated `HOME=$TEST_TMP/h`. (bb-bash-6ru)
- All 3 AI artifacts (Rule / Snippet / Skill) gained 5 verified conventions uniformly: (1) heredoc `<<'EOF'` quoting + pre-escape gotcha; (2) `pr edit-comment` is a full-body REST PUT, not a patch; (3) force-push marks inlines "outdated" but preserves them — re-post on the new line; (4) `git fetch && git log <approve-ref>..HEAD` before approve, plus the Bitbucket Cloud "Reset approvals on new commits" repo-setting caveat; (5) Bitbucket Cloud markdown is Python-Markdown (not GitHub-Flavored), with link to https://support.atlassian.com/bitbucket-cloud/docs/markup-comments/ — fenced code with language works, tables work, HTML tags don't. Skill is verbose with CORRECT/WRONG examples; Rule and Snippet are terser. Each artifact remains standalone (same factual coverage, different format). (bb-bash-y1f)
- `stub_curl_download` helper in `test/test_helper.bash` — bats stub for `curl ... -o file` style download (complement to existing `stub_curl` API-call stub). (bb-bash-k9i)
- README "For AI agents" section now lists three integration paths (CLAUDE.md snippet, rule, skill) with copy-paste curl one-liners for the rule and skill, plus a new "One-shot install" section showcasing `bbb install-agent`.

### Changed
- README fully reframed around the AI-agent use case. Lead promises "tell your agent → done in a minute"; Quick Start is now a ready-to-paste prompt that walks an AI coding agent through running the installer, dropping integration artifacts, and prompting the user for credentials. Adds a "What ships out of the box" table contrasting CLAUDE.md / AGENTS.md / rule / skill, surfaces the session-restart caveat for rule/skill loading, and moves Security / Limitations / Authentication below the agent flow. Cross-tool focus broadened beyond Claude Code (Cursor, Copilot, Codex, Aider). (bb-bash-k9i)
- README v4 — human-first install (curl-pipe-bash at top), agent section dedicated after Setup (install-agent + ships-out-of-box table + agent prompt examples). Added "Pick any one — each artifact is fully self-contained" note above the table. Installer details extracted to `docs/installation.md`. (bb-bash-6ru)
- `--claudemd` flag renamed to `--claude` for shorter CLI surface. (bb-bash-on9)
- `docs/CLAUDE.md.example` deleted (redundant with README "For AI agents" section + new `docs/agents/README.md`). (bb-bash-6ru)
- Brought `bb-bash-snippet.md` to full self-sufficiency (added token scopes, edit-own-only caveat, "When NOT to use" section, conventions block) so it works standalone like Rule/Skill. (bb-bash-6ru)
- Standardized `## References` block across all 3 artifacts (same 3-link shape: commands.md, bb-bash repo, Bitbucket REST API). (bb-bash-6ru)
- `bbb` top-level guard now short-circuits auth/repo resolution for `install-agent` / `help` subcommands so they run without `.env` or a Bitbucket-repo CWD. `usage()` uses defensive defaults (`${WORKSPACE:-<workspace>}`) so it renders correctly through the short-circuit path. (bb-bash-k9i)

## [0.1.1] - 2026-05-27

### Fixed
- `scripts/install.sh` failed under `curl --proto '=https' --tlsv1.2 -fsSL ... | bash` with `BASH_SOURCE[0]: unbound variable` because the entry-point guard dereferenced an empty array under `set -u`. Replaced `${BASH_SOURCE[0]}` with `${BASH_SOURCE[0]:-$0}` so the guard works in both direct-invoke and stdin-pipe modes. Added a bats regression test (`test/test_install_helpers.bats`) that feeds the script via stdin and asserts the guard does not trip `set -u`. (bb-bash-bhf)

### Added
- `scripts/install.sh` — one-line curl-pipe-bash installer:
  `curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/restarter/bb-api/main/scripts/install.sh | bash`
  Installs the latest tagged release into `~/.local/share/bb-api/` and symlinks it into `/usr/local/bin/` (writable) or `~/.local/bin/`. On first install creates `.env` from `.env.example` (chmod 600 via `umask 077`); never overwrites `.env` on update. Refreshes `.env.example` (chmod 644) each run so users can diff for new variables. Writes a `VERSION` marker for skip-if-same-tag fast path. Hardened curl flags (`--proto =https --tlsv1.2 --max-redirs 5`); fetches from `/releases/latest`; SemVer-whitelists the tag before interpolating into download URLs.
- `BB_API_USER_ONLY=1` env var — force `~/.local/bin` install regardless of `/usr/local/bin` writability.
- `BB_API_FORCE=1` env var — override the refusal to overwrite a pre-existing non-symlink at the target PATH location.

## [0.1.0] - 2026-05-27

### Added
- `pr decline <id> [id ...]` — close PR without merging; batch-capable
- `pr merge <id> [--squash|--commit|--ff] [--delete-branch] [--message=...]` — merge PR; default strategy is `merge_commit`
- `pr checks <id>` — show PR statuses + Bitbucket Pipelines for the source branch; degrades gracefully when token lacks `read:pipeline` scope
- `pr open <id>` — open PR in default browser (macOS `open`, Linux `xdg-open`, fallback prints URL)
- `pr update <id> [--title=...] [--description=...] [--reviewers=u1,u2]` — edit PR metadata
- `pr list` filters: `--state=open|merged|declined|all`, `--author=<user>` (default `--state=open` preserves prior behavior)
- Auto-detect Bitbucket workspace/repo from the git remote in the current directory; supports `BB_API_REMOTE` override and scans for any `bitbucket.org` remote (`origin`, `bb`, `upstream`, ...). URL parser normalizes trailing slash and `.git`, validates parsed slugs, uses anchored regex for host matching
- `--soft` mode for the internal `api_post` and `api_get` helpers (returns body + non-zero exit instead of dying)
- `batch_action` internal helper used by all batch commands
- Top-level execution guard in `bb-api` (`[[ "${BASH_SOURCE[0]}" == "${0}" ]]`) so the script can be sourced as a library by tests
- bats smoke tests for helpers, PR commands, and live-API skeleton (gated by `BB_API_TEST_LIVE=1`)
- GitHub Actions CI: SHA-pinned shellcheck + bats-core 1.11.0 on push/PR
- `docs/` folder: `commands.md`, `design.md`, `contributing.md`, `CLAUDE.md.example`
- Project `CLAUDE.md`: filled-in Build & Test, Architecture, Conventions sections
- `resolve_script_dir()` helper in `bb-api` — portable, cycle-safe symlink resolution (macOS bash 3.2 compatible; no `readlink -f` / `realpath` needed). Refuses cycles via a 40-hop cap; dies with a contextual message on broken symlinks; uses logical `pwd` so symlinks in the parent directory chain are preserved.

### Changed
- **BREAKING:** `pr approve <id>` now accepts 1+ IDs (batch); per-PR output line instead of single-line summary
- **BREAKING:** `pr inline-old` removed; use `pr inline --old <id> <path> <line> <text>` instead
- **BREAKING:** `BB_API_WORKSPACE` and `BB_API_REPO` no longer required at load time — auto-detected from git remote. Still accepted as env-var override for invocations outside a git repo (or to force a specific repo)
- `.env.example` slimmed to credentials (`BB_API_EMAIL`, `BB_API_TOKEN`) + optional `BB_API_REMOTE`
- `bb-api` `SCRIPT_DIR` now resolves symlinks before computing the script's directory, so `.env` discovery works when bb-api is invoked through a symlink (e.g. `/usr/local/bin/bb-api -> ~/.local/share/bb-api/bb-api`). Existing direct invocations (cloned-into-place install, tests sourcing bb-api) behave identically — only the symlink path changes.

### Known limitations
- `pr list --reviewer=<user>` not implemented in this release: Bitbucket BBQL doesn't support `reviewers.username` filtering. Workaround: filter the output of `pr list` with `jq`. Tracked in bb-bash-oja.
- `pr update --reviewers=u1,u2` passes Bitbucket usernames. Bitbucket has been deprecating username as a stable identifier — `account_id` / `uuid` migration tracked in bb-bash-oja.

### Migration Notes
- If you relied on `bb-api pr inline-old ...`, rewrite as `bb-api pr inline --old ...`
- If you scripted `bb-api pr approve <id>` and parsed its single-line output, the format is now per-PR (`PR #<id> approved by <name>`)
- If your `.env` had `BB_API_WORKSPACE`/`BB_API_REPO`, you can remove them — auto-detect from git remote will resolve them. Keep them if your invocations happen outside a git repo
- Tokens now also need `read:pipeline:bitbucket` scope if you want `pr checks` to show Bitbucket Pipelines data (gracefully omitted if not granted)
