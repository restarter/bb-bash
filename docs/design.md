# Design

## Single-file bash script

bb-bash is one executable script (`bbb` on disk). Dependencies: `curl`, `jq`. No build step, no package manager.

## Sections

The script is divided into clearly-labeled sections (line numbers shift over time — refer by label):

1. **Usage docstring** — header comment doubles as inline help
2. **Helpers** — `die`, `resolve_script_dir`, `require_args`, `require_numeric`, `require_pipeline_scan` (validates `BB_BASH_PIPELINE_SCAN` and publishes the `PIPELINE_SCAN` global — must be called as a plain statement in the caller's shell, never in a subshell), `normalize_raw_endpoint` (the same plain-statement pattern: validates a raw endpoint and publishes `RAW_ENDPOINT`), `parse_reviewers` (same pattern: validates a `--reviewers=` list and publishes `REVIEWER_IDS` / `REVIEWERS_DEFAULT`), `default_reviewer_ids`, `verify_reviewers` (plain statement: dies unless the returned PR carries exactly the requested reviewers), `urlencode`, `resolve_workspace_repo`, `batch_action`, and the `JQ_NORM` jq prelude that normalizes Bitbucket state vocabularies for every renderer. `resolve_script_dir` is defined here (not in the top-level guard) so tests can source bbb and exercise it directly; it anchors `.env` discovery to the real script directory by following symlinks portably (no `readlink -f`).
3. **API helpers** — `api_get`, `api_get_paged`, `api_post` (GET/POST support `--soft`), `api_put`, `api_delete`, `api_post_once` (one POST whose status and curl exit reach the caller), and `api_get_to_file` (binary-safe GET into a file)
4. **Commands** — `cmd_pr_*`, `cmd_pipeline_*`, `cmd_raw*` functions, plus the shared `pipelines_for_pr` / `find_pipeline` / `pipeline_step_log` helpers they build on
5. **`usage()`** — printed help text
6. **`main()` router** — `case` dispatch for `pr <subcmd>`, `pipeline <subcmd>`, `raw`, `raw-post`
7. **Top-level guard** — `[[ "${BASH_SOURCE[0]}" == "${0}" ]]` so the script can be sourced by tests as a library; imperative setup (resolve, BASE_URL, AUTH, main "$@") runs only on direct invocation

## Auto-detect precedence (authoritative)

When `resolve_workspace_repo` runs at script start, it resolves `WORKSPACE` and `REPO` in this order:

1. **`BB_BASH_REMOTE=<name>` env var** — use this exact remote's URL
2. **`origin` remote** if its URL matches `(^|@|/)(ssh\.)?bitbucket\.org[:/]`
3. **First remote** whose URL matches `(^|@|/)(ssh\.)?bitbucket\.org[:/]` (covers `bb`, `bitbucket`, `upstream`, ...)
4. **Fallback** to `BB_BASH_WORKSPACE` + `BB_BASH_REPO` env vars
5. **Error** with a multi-line help message listing the four resolution sources attempted

Each step short-circuits as soon as it produces a parseable URL.

The env vars are a fallback, not an override: inside a checkout with a `bitbucket.org` or `ssh.bitbucket.org` remote they are ignored, for read and write commands alike. To target another repository from inside such a checkout, set `BB_BASH_REMOTE` or run outside it.

## URL parsing

Two formats supported:

- SSH: `git@bitbucket.org:workspace/repo.git` or `git@ssh.bitbucket.org:workspace/repo.git` (also as `ssh://git@<host>[:PORT]/workspace/repo.git`)
- HTTPS: `https://[user@]bitbucket.org[:PORT]/workspace/repo.git`

Normalization order (per source URL):

1. Strip trailing `/`
2. Strip `.git` suffix
3. Strip trailing `/` again (catches `.git/`)
4. Drop everything up to and including `bitbucket.org[:/]`; for a scheme URL (`ssh://`, `https://`) with a numeric `:PORT`, drop everything up to and including `bitbucket.org:PORT/`
5. `WORKSPACE` = first path segment; `REPO` = second path segment (additional path segments dropped)
6. Validate both against `^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,99}$`

Ports:

- Accepted, port stripped: `ssh://git@bitbucket.org:22/ws/repo.git`, `https://user@bitbucket.org:443/ws/repo.git`
- scp form has no port: `git@bitbucket.org:12345/repo.git` is workspace `12345`; `git@bitbucket.org:22/ws/repo.git` is refused with a hint to use `ssh://`

## Host-match safety

The check `[[ "$url" =~ (^|@|/)(ssh\.)?bitbucket\.org[:/] ]]` uses anchored regex to reject false positives like:

- `git@evil.bitbucket.org.attacker.com:foo/bar.git` (the literal `bitbucket.org` appears but not in the host position)
- `https://example.com?ref=bitbucket.org/...` (in query, not host)
- `git@foo.bitbucket.org:foo/bar.git` (`ssh.` is the only subdomain accepted)

## Env precedence (full)

| Source | Purpose | Precedence |
|---|---|---|
| `.env` next to the real script (symlinks resolved via `resolve_script_dir`) | email/token (rarely changes) | Loaded first if file exists |
| Shell env vars | Override for one-off invocations | Overrides `.env` |
| `git remote` URLs (via `resolve_workspace_repo`) | Workspace/repo per cwd | Used whenever a Bitbucket remote is found (`BB_BASH_REMOTE` picks which); `BB_BASH_WORKSPACE` / `BB_BASH_REPO` are read only when none is |

## `--soft` mode

`api_get --soft`, `api_post --soft` and `api_put --soft` change the on-error behavior:

| Mode | HTTP <400 | HTTP >=400 |
|---|---|---|
| Default | echo body, exit 0 | extract `error.message`, call `die`, exit 1 |
| `--soft` | echo body, exit 0 | echo body, **return 1** (no die) |

Soft mode is used by:

- Batch commands (`pr approve`, `pr decline`, `pr request-changes`, `pr draft`, `pr ready`) — one failure shouldn't kill the whole loop. `pr draft` / `pr ready` are why `api_put` has a soft mode at all: they go through `batch_action --method=PUT`, and without it the first bad id would `die` and the remaining ids would never be called.
- Optional endpoints (`pr checks` pipelines) — degrade gracefully when token lacks scope. `pr logs` / `pipeline log` use `--soft` only to give a readable message before dying: the scope is mandatory for them, there is nothing to degrade to.

Note that `--soft` governs only HTTP status, not the `curl` invocation itself: every `api_*` helper `die`s on a non-zero `curl` exit (a DNS/TLS/connection failure), soft mode or not, so a transport error is never mistaken for an empty successful response.

Callers under `set -e` (which the script enables at top) SHOULD use the `if … then … else … fi` form when invoking `--soft`. A bare `x=$(api_get --soft …) || …` is safe **only** when the assignment stands alone (a separate `local x` declaration first): `local x=$(…) || …` masks the exit status because `local` itself succeeds. `pipelines_for_pr` uses the `if` form; the `|| return 1` sites in it keep the declaration separate.

```bash
if resp=$(api_post --soft "$endpoint" "{}"); then
    # success branch
else
    # failure branch — see the subshell caveat below
fi
```

**The `$( )` swallows the transport `die`.** The guarantee above holds inside the helper, not at the call site: `die` runs in the command substitution's subshell, so it exits *that* subshell, prints to stderr, and hands the caller nothing but a non-zero status — indistinguishable from the `--soft` HTTP-error return. The failure branch then parses an empty body, and `jq`'s `// "unknown error"` fallback does not fire on empty input (it falls through on `null`/`false`, and there is no input value at all), so the caller reports a blank error and carries on. `batch_action` shipped exactly that bug: a dead network printed `error:` with no message for every id and the batch still exited `0`.

So in the failure branch, **an empty body is not an HTTP error** — it means the helper died. Treat it as fatal:

```bash
else
    if [[ -z "$resp" ]]; then
        die "empty response from Bitbucket at PR #${id} (network failure, or an empty error body) - batch aborted"
    fi
    # real HTTP error: parse the body
fi
```

## Writes that must not repeat

`pipeline run` starts a real run per request, so its POST goes through `api_post_once`, which returns the body, the HTTP status and curl's exit status instead of dying. The caller needs all three to separate "refused, nothing started" (4xx, or no connection at all) from "unknown, it may have started" (timeout, 408, 5xx, or a 2xx without a build number). `api_post` cannot express that: it reports both as one error message. Neither the helper nor the command retries, and the helper passes `--retry 0` because a `retry` line in the user's `~/.curlrc` would otherwise make curl repeat the POST by itself.

The run is then read back and compared with the request. A mismatch still prints `build=<n>`, because the run exists and the caller may have to act on it, but exits non-zero.

## Collection pagination

`api_get_paged <endpoint>` is the shared reader for Bitbucket collection responses. It calls `api_get` page by page and emits one JSON object whose `.values` array contains the merged values, preserving the ordinary API and transport-error contract.

Bitbucket's `.next` value is absolute. The helper follows it only when it begins with the current repository `BASE_URL` and its raw path exactly matches the initial collection path; it then strips the base prefix and gives the repository-relative endpoint back to `api_get`. A different host, repository, or collection path is fatal. Exact raw-path pinning rejects literal and percent-encoded traversal before curl can normalize it, preventing response-controlled pagination data from redirecting an authenticated request.

`BB_BASH_MAX_PAGES` bounds the loop (default 100, allowed 1-1000). Reaching the cap with a remaining `.next` preserves valid merged JSON on stdout and prints a truncation warning on stderr. A reader is therefore either complete or visibly partial.

Use complete pagination for normal user-facing collections (`pr list`, comments, commit statuses, and pipeline steps). Do not apply it to deliberately bounded views: pipeline discovery uses `BB_BASH_PIPELINE_SCAN`, and diffstat uses one 100-item page plus its existing truncation notice.

Comments are sorted only after all pages have been merged. Their public output order is newest-first across the whole result, never merely newest-first within each page.

## Error handling philosophy

- `die <msg>` — print to stderr with `Error:` prefix, `exit 1`
- API helpers `die` on HTTP >=400 by default (fail fast for single-PR commands)
- `--soft` flag opts into continue-on-error semantics (batch and optional endpoints)
- All command functions run under `set -euo pipefail`
- User-input-to-JSON always goes through `jq --arg` or `jq -Rs` (eliminates JSON-injection class of bugs)

## Draft state: a flag on the PR, not a state

Verified live against Bitbucket Cloud (bb-bash-smx, 2026-08-07). A draft PR is `state=OPEN` with `draft=true` — `draft` is a separate boolean on the PR object, present on `GET /pullrequests` (list) and `GET /pullrequests/<id>` alike. So `--state` keeps its existing vocabulary and gains no `draft` value: filtering by state would misrepresent the API and collide with `open|merged|declined|superseded|all`. `pr list` marks a draft with a `[draft]` token **after** the state bracket rather than replacing it, so anything parsing `[OPEN]` keeps working.

**A draft-only PUT needs no title; a destination-only PUT does.** This pair is the point — they look alike and behave oppositely. `cmd_pr_update` carries a read-back-and-resend workaround because Bitbucket rejects a `PUT {destination}` unless a `title` rides along (see the comment at its `dest_set` branch). `PUT {"draft":false}` has no such requirement: it succeeds alone, the title survives, and `description` and `reviewers` are untouched. Do not copy the `--destination` precedent into `cmd_pr_draft` — it would add a round trip for nothing.

Two more verified facts: setting `draft` to the value it already holds returns 200 with that value, so `pr draft` / `pr ready` are idempotent with no "nothing to do" arm to write (contrast `cmd_pr_unrequest_changes`, whose 404 arm exists precisely because DELETE could not distinguish "no changes-request" from "no such PR"). And `pr decline` on a draft leaves `state=DECLINED, draft=false` — declining clears the flag.

## Raw escape hatches: four verbs, not `--method=`

`raw` (GET), `raw-post`, `raw-put` and `raw-delete` are separate commands rather than one `raw --method=<verb>`. The API helpers they wrap do not have a common shape: `api_put` returns a response body, while `api_delete` returns only an HTTP status code (`curl -o /dev/null -w "%{http_code}"`). A single `--method=` command would have to branch on the method internally to decide whether to pipe through `jq`, and would need a conditional argument count, since PUT takes a payload and DELETE does not. Separate verbs keep `require_args` exact per command and make the output difference visible in the help text instead of hiding it. A future PATCH would be added the same way.

`raw --output=<file>` goes through `api_get_to_file`, because `api_get` captures the body with `$( )` and bash drops NUL bytes there. curl writes the bytes straight to a temp file next to the target (`mktemp "<file>.part.XXXXXX"`), and the file is published only after a successful status: without `--force` with `link` (link(2) fails if the name exists in any form, including a dangling symlink or a file that appeared during the download; two-operand `ln` would drop the file inside an existing directory), with `--force` with `mv -f` after refusing a directory. A directory created between that check and `mv -f` is an accepted limit (no portable exact-destination rename). Every failure path and an INT/TERM/HUP interrupt remove the temp file. The redirect rule is the same as `api_get`: `-L`, never `--location-trusted`. Every raw verb first runs `normalize_raw_endpoint`: a missing leading `/` is added, a full URL is refused, so credentials only ever go to `BASE_URL`.

`raw-delete` **dies on HTTP >=400**, whereas `cmd_pr_delete_comment` prints `Failed to delete comment N (HTTP 404)` and exits `0`. Not an inconsistency to be flattened: `pr delete-comment` names a specific comment and can afford a friendly line, but the escape hatch has no domain context, and its callers — a shell script under `set -e`, or an agent reading the exit status rather than parsing stdout — need the failure in the exit code. (Whether `pr delete-comment` should also fail loudly is a separate question, deliberately left alone here.)

## Shared renderers

`render_diffstat <pr_id> [--totals]` is the single renderer for `/diffstat`, used by both `pr show` (file list) and `pr diff --stat` (totals + file list). It exists because the same rendering in two commands drifts: `pr show` already had the jq for it, and `--stat` would have been a second copy.

Two decisions ride in it. It fetches **once** and renders both the totals and the list from that body, so a caller wanting both does not pay for the endpoint twice. And it requests `pagelen=100` (Bitbucket's cap) with a `.next` check, because the endpoint's default page silently truncated wide PRs. For a file list that is merely incomplete; for `--stat` it would be a *wrong number*, so the count is rendered as `100+` when more exist rather than a flat, confidently incorrect `100`. Same reasoning as the pipeline scan-window hint: do not print a figure the data does not support.

## Known constraints

- **Token in process listings.** `curl -u email:token` puts credentials in process args, visible via `ps` on the same user. Acceptable for personal CLI; for shared systems use `curl --config -` pattern (deferred to `bb-bash-oja`).
- **Reviewers by uuid / account_id only.** Bitbucket Cloud answers any `{username: ...}` reviewer object with HTTP 400 "Malformed reviewers list" (reproduced 2026-12-06 with uuids, account ids and nicknames all sent under the `username` key). `parse_reviewers` maps each value to `{uuid}` or `{account_id}` and refuses anything else; `verify_reviewers` compares the PR the write returns with the request in both directions. `@default` reads `/effective-default-reviewers` (what the web UI applies; the API never adds defaults by itself) and drops the PR author. `pr create` resolves `@default` after the POST, from the created PR's author, because the usual token lacks the scope for `GET /user`.
- **`pr list --reviewer` not implemented.** BBQL doesn't support filtering on `reviewers.username` (only `reviewers.uuid`). Workaround: pipe `pr list --state=all` through `jq` for client-side filter.
- **Auto-detect requires git in PATH.** When falling back to env vars (step 4), git is not invoked.
