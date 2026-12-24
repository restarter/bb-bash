#!/usr/bin/env bats

load test_helper

setup() {
    stub_paths
    load_bbb
}

teardown() {
    stub_paths_teardown
}

@test "pr decline: success format with single ID" {
    stub_curl '{"state":"DECLINED","id":42}' 200
    run cmd_pr_decline 42
    [ "$status" -eq 0 ]
    contains "$output" '*PR #42*'
    contains "$output" '*declined*'
    contains "$(last_curl_call)" '*/pullrequests/42/decline*'
}

@test "pr decline: batch continues on per-item failure" {
    stub_curl_seq \
        200 '{"state":"DECLINED"}' \
        404 '{"error":{"message":"PR not found"}}' \
        200 '{"state":"DECLINED"}'
    run cmd_pr_decline 1 2 3
    [ "$status" -eq 0 ]
    contains "$output" '*PR #1*declined*'
    contains "$output" '*PR #2*error*'
    contains "$output" '*PR #3*declined*'
    # Verify all three endpoints actually hit (batch didn't short-circuit on the 404)
    contains "$(nth_curl_call 1)" '*/pullrequests/1/decline*'
    contains "$(nth_curl_call 2)" '*/pullrequests/2/decline*'
    contains "$(nth_curl_call 3)" '*/pullrequests/3/decline*'
}

@test "pr approve: requires at least one ID" {
    run cmd_pr_approve
    [ "$status" -ne 0 ]
    contains "$output" '*Usage*'
}

@test "pr approve: sends correct endpoint" {
    stub_curl '{"user":{"display_name":"alice"}}' 200
    run cmd_pr_approve 5
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/pullrequests/5/approve*'
}

@test "pr request-changes: requires at least one ID" {
    run cmd_pr_request_changes
    [ "$status" -ne 0 ]
    contains "$output" '*Usage*'
}

@test "pr request-changes: sends correct endpoint and reports the reviewer" {
    stub_curl '{"user":{"display_name":"alice"},"state":"changes_requested"}' 200
    run cmd_pr_request_changes 5
    [ "$status" -eq 0 ]
    contains "$output" '*PR #5*changes requested by*alice*'
    contains "$(last_curl_call)" '*/pullrequests/5/request-changes*'
    # Non-destructive: must NOT hit the decline endpoint.
    not_contains "$(last_curl_call)" '*/decline*'
}

@test "pr request-changes: batch continues on per-item failure" {
    stub_curl_seq \
        200 '{"user":{"display_name":"alice"}}' \
        404 '{"error":{"message":"PR not found"}}' \
        200 '{"user":{"display_name":"bob"}}'
    run cmd_pr_request_changes 1 2 3
    [ "$status" -eq 0 ]
    contains "$output" '*PR #1*changes requested by*alice*'
    contains "$output" '*PR #2*error*'
    contains "$output" '*PR #3*changes requested by*bob*'
    contains "$(nth_curl_call 1)" '*/pullrequests/1/request-changes*'
    contains "$(nth_curl_call 2)" '*/pullrequests/2/request-changes*'
    contains "$(nth_curl_call 3)" '*/pullrequests/3/request-changes*'
}

@test "pr request-changes: rejects non-numeric id in batch" {
    stub_curl '{"user":{"display_name":"alice"}}' 200
    run cmd_pr_request_changes 5 "../foo" 7
    [ "$status" -ne 0 ]
}

@test "pr unrequest-changes: requires at least one ID" {
    run cmd_pr_unrequest_changes
    [ "$status" -ne 0 ]
    contains "$output" '*Usage*'
}

@test "pr unrequest-changes: sends DELETE to the request-changes endpoint" {
    stub_curl_code 204
    run cmd_pr_unrequest_changes 5
    # Exit 0 on a single id: guards the `[[ cond ]] && sleep` errexit trap —
    # as the loop body's last command it returns 1 when the condition is false,
    # which is ALWAYS the case for one id.
    [ "$status" -eq 0 ]
    contains "$output" '*PR #5*withdrawn*'
    contains "$(last_curl_call)" '*-X DELETE*'
    contains "$(last_curl_call)" '*/pullrequests/5/request-changes*'
}

@test "pr unrequest-changes: accepts 200 as success" {
    stub_curl_code 200
    run cmd_pr_unrequest_changes 5
    [ "$status" -eq 0 ]
    contains "$output" '*PR #5*withdrawn*'
}

@test "pr unrequest-changes: 404 says nothing to withdraw, not a bare code" {
    # Verified live: a withdrawal with no changes-request in place returns 404,
    # indistinguishable from a missing PR — the message must name both.
    stub_curl_code 404
    run cmd_pr_unrequest_changes 5
    [ "$status" -eq 0 ]
    contains "$output" '*PR #5*nothing to withdraw*'
    not_contains "$output" '*HTTP 404*'
}

@test "pr unrequest-changes: an unexpected code still surfaces verbatim" {
    stub_curl_code 500
    run cmd_pr_unrequest_changes 5
    [ "$status" -eq 0 ]
    contains "$output" '*PR #5*error*500*'
}

@test "pr unrequest-changes: batch continues on per-item failure" {
    stub_curl_code_seq 204 403 204
    run cmd_pr_unrequest_changes 1 2 3
    [ "$status" -eq 0 ]
    contains "$output" '*PR #1*withdrawn*'
    contains "$output" '*PR #2*error*403*'
    contains "$output" '*PR #3*withdrawn*'
    contains "$(nth_curl_call 1)" '*/pullrequests/1/request-changes*'
    contains "$(nth_curl_call 2)" '*/pullrequests/2/request-changes*'
    contains "$(nth_curl_call 3)" '*/pullrequests/3/request-changes*'
}

@test "pr unrequest-changes: rejects non-numeric id in batch" {
    stub_curl_code 204
    run cmd_pr_unrequest_changes 5 "../foo" 7
    [ "$status" -ne 0 ]
}

@test "pr draft: sends a PUT with draft:true" {
    stub_curl '{"id":12,"state":"OPEN","draft":true}' 200
    run cmd_pr_draft 12
    [ "$status" -eq 0 ]
    contains "$output" '*PR #12*marked draft*'
    contains "$(last_curl_call)" '*-X PUT*'
    contains "$(last_curl_call)" '*/pullrequests/12*'
    contains "$(last_curl_call)" '*{"draft":true}*'
}

@test "pr ready: sends a PUT with draft:false" {
    stub_curl '{"id":12,"state":"OPEN","draft":false}' 200
    run cmd_pr_ready 12
    [ "$status" -eq 0 ]
    contains "$output" '*PR #12*marked ready for review*'
    contains "$(last_curl_call)" '*-X PUT*'
    contains "$(last_curl_call)" '*{"draft":false}*'
}

# The suffix reports the server's .state, not the draft flag we just sent:
# "marked draft (draft)" says nothing, "(OPEN)" confirms the PR is still open.
@test "pr draft: success suffix reports the state, not the flag" {
    stub_curl '{"id":12,"state":"OPEN","draft":true}' 200
    run cmd_pr_draft 12
    [ "$status" -eq 0 ]
    contains "$output" '*marked draft (OPEN)*'
}

@test "pr draft: batch hits every id" {
    stub_curl_seq \
        200 '{"id":12,"state":"OPEN","draft":true}' \
        200 '{"id":13,"state":"OPEN","draft":true}'
    BB_BASH_BATCH_DELAY=0 run cmd_pr_draft 12 13
    [ "$status" -eq 0 ]
    contains "$output" '*PR #12*marked draft*'
    contains "$output" '*PR #13*marked draft*'
    contains "$(nth_curl_call 1)" '*/pullrequests/12*'
    contains "$(nth_curl_call 2)" '*/pullrequests/13*'
}

# This is the test that proves api_put --soft was necessary: without it the
# 404 would die and id 3 would never be called.
@test "pr draft: batch continues past a per-item failure" {
    stub_curl_seq \
        200 '{"id":1,"state":"OPEN","draft":true}' \
        404 '{"error":{"message":"PR not found"}}' \
        200 '{"id":3,"state":"OPEN","draft":true}'
    BB_BASH_BATCH_DELAY=0 run cmd_pr_draft 1 2 3
    [ "$status" -eq 0 ]
    contains "$output" '*PR #2*error*PR not found*'
    contains "$output" '*PR #3*marked draft*'
    contains "$(nth_curl_call 3)" '*/pullrequests/3*'
}

@test "pr draft: requires at least one ID" {
    run cmd_pr_draft
    [ "$status" -ne 0 ]
}

@test "pr ready: requires at least one ID" {
    run cmd_pr_ready
    [ "$status" -ne 0 ]
}

@test "pr draft: rejects a non-numeric id" {
    stub_curl '{"id":1,"state":"OPEN"}' 200
    run cmd_pr_draft abc
    [ "$status" -ne 0 ]
}

@test "pr create --draft: adds draft:true to the payload" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl '{"id":7,"links":{"html":{"href":"https://x/7"}}}' 200
    run cmd_pr_create main "Title" "Some description" --draft
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"draft":true*'
    contains "$(last_curl_call)" '*"description":"Some description"*'
}

@test "pr create: without --draft sends no draft field" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl '{"id":7,"links":{"html":{"href":"https://x/7"}}}' 200
    run cmd_pr_create main "Title" "Some description"
    [ "$status" -eq 0 ]
    not_contains "$(last_curl_call)" '*draft*'
}

# The flag is scanned out before the remaining args are joined, so it must not
# leak into the description text.
@test "pr create --draft: the flag does not leak into the description" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl '{"id":7,"links":{"html":{"href":"https://x/7"}}}' 200
    run cmd_pr_create main "Title" --draft "Some description"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"description":"Some description"*'
    not_contains "$(last_curl_call)" '*--draft*'
}

# require_args 2 counts arguments, so this reaches cmd_pr_create and would
# otherwise open a PR titled "--draft".
@test "pr create: --draft in the title position is rejected" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    run cmd_pr_create main --draft
    [ "$status" -ne 0 ]
    contains "$output" '*Title is required*'
}

# The escaped brackets are load-bearing: `contains` matches a shell GLOB, so an
# unescaped '[OPEN]' is the character class O/P/E/N. In the not_contains case
# below an unescaped class would pass silently and test nothing.
@test "pr list: marks a draft PR without touching the state bracket" {
    stub_curl '{"values":[{"id":12,"state":"OPEN","draft":true,"title":"T","author":{"display_name":"A"},"source":{"branch":{"name":"s"}},"destination":{"branch":{"name":"d"}}}]}' 200
    run cmd_pr_list
    [ "$status" -eq 0 ]
    contains "$output" '*PR #12 \[OPEN\] \[draft\] T*'
}

@test "pr list: leaves a non-draft PR line unchanged" {
    stub_curl '{"values":[{"id":11,"state":"OPEN","draft":false,"title":"T","author":{"display_name":"A"},"source":{"branch":{"name":"s"}},"destination":{"branch":{"name":"d"}}}]}' 200
    run cmd_pr_list
    [ "$status" -eq 0 ]
    contains "$output" '*PR #11 \[OPEN\] T*'
    not_contains "$output" '*\[draft\]*'
}

@test "pr show: reports draft state" {
    stub_curl_seq \
        200 '{"id":12,"state":"OPEN","draft":true,"title":"T","author":{"display_name":"A"},"source":{"branch":{"name":"s"}},"destination":{"branch":{"name":"d"}},"participants":[],"links":{"html":{"href":"https://x/12"}}}' \
        200 '{"values":[]}'
    run cmd_pr_show 12
    [ "$status" -eq 0 ]
    contains "$output" '*Draft:       yes*'
}

@test "pr show: reports a non-draft PR as no" {
    stub_curl_seq \
        200 '{"id":12,"state":"OPEN","draft":false,"title":"T","author":{"display_name":"A"},"source":{"branch":{"name":"s"}},"destination":{"branch":{"name":"d"}},"participants":[],"links":{"html":{"href":"https://x/12"}}}' \
        200 '{"values":[]}'
    run cmd_pr_show 12
    [ "$status" -eq 0 ]
    contains "$output" '*Draft:       no*'
}

@test "pr inline: --old flag sends 'from' field + path + text in payload" {
    stub_curl '{"id":1,"inline":{"path":"x.ts","from":10},"links":{"html":{"href":"http://x"}}}' 200
    run cmd_pr_inline --old 5 "x.ts" 10 "old code comment"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"from":10*'
    not_contains "$(last_curl_call)" '*"to":10*'
    contains "$(last_curl_call)" '*"path":"x.ts"*'
    contains "$(last_curl_call)" '*"old code comment"*'
}

@test "pr inline: default sends 'to' field + path + text in payload" {
    stub_curl '{"id":2,"inline":{"path":"y.ts","to":20},"links":{"html":{"href":"http://y"}}}' 200
    run cmd_pr_inline 5 "y.ts" 20 "new code comment"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"to":20*'
    not_contains "$(last_curl_call)" '*"from":20*'
    contains "$(last_curl_call)" '*"path":"y.ts"*'
    contains "$(last_curl_call)" '*"new code comment"*'
}

@test "pr open: prints URL when no opener available" {
    stub_curl '{"links":{"html":{"href":"https://bitbucket.org/ws/repo/pull-requests/42"}}}' 200
    stub_uname "BSD"
    run cmd_pr_open 42
    [ "$status" -eq 0 ]
    contains "$output" '*pull-requests/42*'
}

@test "pr merge: usage error without ID" {
    run cmd_pr_merge
    [ "$status" -ne 0 ]
    contains "$output" '*Usage*'
}

@test "pr merge: default strategy is merge_commit and payload uses 'type'" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42
    [ "$status" -eq 0 ]
    contains "$output" '*merge_commit*'
    contains "$(last_curl_call)" '*"type":"merge_commit"*'
}

@test "pr merge: --squash flag is reflected in payload" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42 --squash
    [ "$status" -eq 0 ]
    contains "$output" '*squash*'
    contains "$(last_curl_call)" '*"type":"squash"*'
}

@test "pr merge: --ff flag sets type=fast_forward" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42 --ff
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"type":"fast_forward"*'
}

@test "pr merge: --delete-branch sets close_source_branch true" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42 --delete-branch
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"close_source_branch":true*'
}

@test "pr merge: --message included in payload when set" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42 --message="Custom msg"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"message":"Custom msg"*'
}

@test "pr merge: omits message key when --message not passed" {
    stub_curl '{"id":42,"merge_commit":{"hash":"abc1234"}}' 200
    run cmd_pr_merge 42
    [ "$status" -eq 0 ]
    not_contains "$(last_curl_call)" '*"message"*'
}

@test "pr update: nothing-to-update error without flags" {
    run cmd_pr_update 5
    [ "$status" -ne 0 ]
    contains "$output" '*Nothing to update*'
}

@test "pr update: title-only payload" {
    stub_curl '{"id":5,"links":{"html":{"href":"http://x"}}}' 200
    run cmd_pr_update 5 --title="New title"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"title":"New title"*'
    not_contains "$(last_curl_call)" '*"description"*'
}

@test "pr update: --clear-description sends an empty description" {
    # Regression guard for the silent-drop bug fixed in this branch.
    stub_curl '{"id":5,"links":{"html":{"href":"http://x"}}}' 200
    run cmd_pr_update 5 --clear-description
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"description":""*'
}

@test "pr update: empty --description= is refused, nothing is sent" {
    stub_curl '{}'
    run cmd_pr_update 5 --description=
    [ "$status" -ne 0 ]
    contains "$output" '*--clear-description*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: whitespace-only --description is refused" {
    stub_curl '{}'
    run cmd_pr_update 5 "--description=   "
    [ "$status" -ne 0 ]
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: --description-file sends the file content" {
    printf 'line one\nline $two `x`\n' > "$STUB_DIR/d.md"
    stub_curl '{"id":5,"links":{"html":{"href":"u"}}}'
    run cmd_pr_update 5 --description-file="$STUB_DIR/d.md"
    [ "$status" -eq 0 ]
    # `contains` is a case glob: `\\n` matches jq's literal backslash-n; a bare `\n` would match only "n"
    contains "$(last_curl_call)" '*line one\\nline $two `x`*'
}

@test "pr update: --description-file missing or empty is refused, nothing is sent" {
    stub_curl '{}'
    run cmd_pr_update 5 --description-file="$STUB_DIR/nope.md"
    [ "$status" -ne 0 ]
    contains "$output" '*not found*'
    : > "$STUB_DIR/empty.md"
    run cmd_pr_update 5 --description-file="$STUB_DIR/empty.md"
    [ "$status" -ne 0 ]
    contains "$output" '*is empty*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: an empty --description-file= is refused, alone or with --title" {
    stub_curl '{}'
    run cmd_pr_update 5 --description-file=
    [ "$status" -ne 0 ]
    contains "$output" '*not found*'
    run cmd_pr_update 5 --description-file= --title=x
    [ "$status" -ne 0 ]
    contains "$output" '*not found*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: a whitespace-only --description-file is refused, nothing is sent" {
    stub_curl '{}'
    printf '  \n\t\n' > "$STUB_DIR/blank.md"
    run cmd_pr_update 5 --description-file="$STUB_DIR/blank.md"
    [ "$status" -ne 0 ]
    contains "$output" '*is empty*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: a directory as --description-file is refused, nothing is sent" {
    stub_curl '{}'
    run cmd_pr_update 5 --description-file="$STUB_DIR"
    [ "$status" -ne 0 ]
    contains "$output" '*not a regular file*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: a --description-file named - is read as a file, not stdin" {
    stub_curl '{"id":5,"links":{"html":{"href":"u"}}}'
    cd "$STUB_DIR"
    printf 'from the file\n' > ./-
    run cmd_pr_update 5 --description-file=- <<<'from stdin'
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"description":"from the file"*'
    not_contains "$(last_curl_call)" '*from stdin*'
}

@test "pr update: two description flags are refused" {
    stub_curl '{}'
    run cmd_pr_update 5 --description=x --clear-description
    [ "$status" -ne 0 ]
    contains "$output" '*only one of*'
}

# Bitbucket Cloud answers HTTP 400 "Malformed reviewers list" to any
# {username: ...} object, so reviewers go out as {uuid} or {account_id} and the
# PR the PUT returns is checked against the requested set.
@test "pr update: a braced uuid is sent as a uuid object" {
    stub_curl '{"id":5,"title":"T","reviewers":[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}],"links":{"html":{"href":"u"}}}' 200
    run cmd_pr_update 5 --reviewers={5e8575f3-88b1-4d98-af49-d69e85a82228}
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"reviewers":\[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}\]*'
    contains "$(last_curl_call)" '*"title":"T"*'
    not_contains "$(last_curl_call)" '*username*'
}

@test "pr update: a bare uuid gets its braces, an account id is sent as account_id" {
    stub_curl '{"id":5,"title":"T","reviewers":[{"uuid":"{14041a61-2707-40d7-923b-8a568062ad1f}","account_id":"x"},{"uuid":"{abc}","account_id":"557058:3bf2c235-fcdf-4cc4-819e-dbe2a427dcce"}],"links":{"html":{"href":"u"}}}' 200
    run cmd_pr_update 5 --reviewers="14041A61-2707-40D7-923B-8A568062AD1F, 557058:3bf2c235-fcdf-4cc4-819e-dbe2a427dcce"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*{"uuid":"{14041a61-2707-40d7-923b-8a568062ad1f}"}*'
    contains "$(last_curl_call)" '*{"account_id":"557058:3bf2c235-fcdf-4cc4-819e-dbe2a427dcce"}*'
}

@test "pr update: a username is refused before anything is sent" {
    stub_curl '{}'
    run cmd_pr_update 5 --reviewers=alice,5e8575f3-88b1-4d98-af49-d69e85a82228
    [ "$status" -ne 0 ]
    contains "$output" "*unrecognized reviewer: 'alice'*"
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr update: an empty --reviewers= is refused, --clear-reviewers sends []" {
    stub_curl '{}'
    run cmd_pr_update 5 --reviewers=,
    [ "$status" -ne 0 ]
    contains "$output" '*--clear-reviewers*'
    [ ! -s "$STUB_DIR/.calls" ]

    stub_curl '{"id":5,"title":"T","reviewers":[],"links":{"html":{"href":"u"}}}' 200
    run cmd_pr_update 5 --clear-reviewers
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"reviewers":\[\]*'
}

@test "pr update: --reviewers and --clear-reviewers together are refused" {
    stub_curl '{}'
    run cmd_pr_update 5 --reviewers=5e8575f3-88b1-4d98-af49-d69e85a82228 --clear-reviewers
    [ "$status" -ne 0 ]
    contains "$output" '*only one of --reviewers, --clear-reviewers*'
}

@test "pr update: fails loudly when the PR's reviewers differ from the request" {
    stub_curl '{"id":5,"title":"T","reviewers":[{"uuid":"{14041a61-2707-40d7-923b-8a568062ad1f}","display_name":"Other"}],"links":{"html":{"href":"u"}}}' 200
    run cmd_pr_update 5 --reviewers=5e8575f3-88b1-4d98-af49-d69e85a82228
    [ "$status" -ne 0 ]
    contains "$output" '*not applied as requested*'
    contains "$output" '*Other*'
}

@test "pr update: @default reads the author and the default reviewers, drops the author" {
    stub_curl_seq 200 '{"id":5,"title":"T","author":{"uuid":"{df81986e-1741-49e7-aec5-4c61d0cb323e}"}}' \
                  200 '{"values":[{"user":{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}},{"user":{"uuid":"{df81986e-1741-49e7-aec5-4c61d0cb323e}"}}]}' \
                  200 '{"id":5,"title":"T","reviewers":[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"},{"uuid":"{14041a61-2707-40d7-923b-8a568062ad1f}"}],"links":{"html":{"href":"u"}}}'
    run cmd_pr_update 5 --reviewers=@default,14041a61-2707-40d7-923b-8a568062ad1f
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 2)" '*/effective-default-reviewers*'
    contains "$(nth_curl_call 3)" '*{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}*'
    contains "$(nth_curl_call 3)" '*{"uuid":"{14041a61-2707-40d7-923b-8a568062ad1f}"}*'
    not_contains "$(nth_curl_call 3)" '*df81986e-1741-49e7-aec5-4c61d0cb323e*'
}

@test "pr create --reviewers: reviewers go in the POST and are checked" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl '{"id":7,"reviewers":[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}],"links":{"html":{"href":"https://x/7"}}}' 200
    run cmd_pr_create main "Title" "Some description" --reviewers=5e8575f3-88b1-4d98-af49-d69e85a82228
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*"reviewers":\[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}\]*'
    contains "$(last_curl_call)" '*"description":"Some description"*'
    not_contains "$(last_curl_call)" '*--reviewers*'
}

@test "pr create --reviewers=@default: adds the defaults without the author after the POST" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl_seq 201 '{"id":7,"author":{"uuid":"{df81986e-1741-49e7-aec5-4c61d0cb323e}"},"reviewers":[],"links":{"html":{"href":"https://x/7"}}}' \
                  200 '{"values":[{"user":{"uuid":"{df81986e-1741-49e7-aec5-4c61d0cb323e}"}},{"user":{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}}]}' \
                  200 '{"id":7,"reviewers":[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}","display_name":"Artem"}],"links":{"html":{"href":"https://x/7"}}}'
    run cmd_pr_create main "Title" --reviewers=@default
    [ "$status" -eq 0 ]
    not_contains "$(nth_curl_call 1)" '*reviewers*'
    contains "$(nth_curl_call 3)" '*-X PUT*'
    contains "$(nth_curl_call 3)" '*"reviewers":\[{"uuid":"{5e8575f3-88b1-4d98-af49-d69e85a82228}"}\]*'
    contains "$output" '*PR #7 created*'
    contains "$output" '*Reviewers: Artem*'
}

@test "pr create --reviewers: a username is refused before the PR is created" {
    stub_git --branch=feature/x "origin=https://bitbucket.org/ws/repo.git"
    stub_curl '{}'
    run cmd_pr_create main "Title" --reviewers=alice
    [ "$status" -ne 0 ]
    [ ! -s "$STUB_DIR/.calls" ]
}

# --destination makes TWO calls (GET the title, then PUT), so these need
# stub_curl_seq — a single-shot stub_curl hands the same body to both and the
# assertion would pass for the wrong reason.
@test "pr update: --destination alone reads the current title and sends both" {
    stub_curl_seq 200 '{"id":5,"title":"Existing title"}' \
                  200 '{"id":5,"links":{"html":{"href":"http://x"}}}'
    run cmd_pr_update 5 --destination=main
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 1)" '*/pullrequests/5*'
    contains "$(nth_curl_call 2)" '*"title":"Existing title"*'
    contains "$(nth_curl_call 2)" '*"destination":{"branch":{"name":"main"}}*'
}

@test "pr update: --destination with --title does not re-read the PR" {
    stub_curl '{"id":5,"links":{"html":{"href":"http://x"}}}' 200
    run cmd_pr_update 5 --destination=main --title="Explicit title"
    [ "$status" -eq 0 ]
    # The very first call is already the PUT: no title read-back was needed.
    contains "$(nth_curl_call 1)" '*"title":"Explicit title"*'
    contains "$(nth_curl_call 1)" '*"destination":{"branch":{"name":"main"}}*'
    [ -z "$(nth_curl_call 2)" ]
}

@test "pr update: --destination dies when the current title cannot be read" {
    # Regression pin for the `// empty` guard. Without it jq returns the literal
    # string "null" and the retarget would OVERWRITE the title with it.
    stub_curl_seq 200 '{"id":5}'
    run cmd_pr_update 5 --destination=main
    [ "$status" -ne 0 ]
    contains "$output" '*could not read the current title*'
    # And no PUT was attempted.
    [ -z "$(nth_curl_call 2)" ]
}

@test "pr update: --destination with an empty value is rejected" {
    run cmd_pr_update 5 --destination=
    [ "$status" -ne 0 ]
    contains "$output" '*--destination requires a branch name*'
}

@test "pr list: --state=foo rejected" {
    run cmd_pr_list --state=foo
    [ "$status" -ne 0 ]
    contains "$output" '*Unknown --state*'
}

@test "pr list: --state=open accepted, query contains state=OPEN" {
    stub_curl '{"values":[]}' 200
    run cmd_pr_list --state=open
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*state=OPEN*'
}

@test "pr list: --state=all sends every state as a repeated parameter" {
    stub_curl '{"values":[]}'
    run cmd_pr_list --state=all
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*state=OPEN&state=MERGED&state=DECLINED&state=SUPERSEDED*'
}

@test "pr list: a single --state sends exactly one state" {
    stub_curl '{"values":[]}'
    run cmd_pr_list --state=merged
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*state=MERGED*'
    not_contains "$(last_curl_call)" '*state=OPEN*'
}

@test "pr list: --branch filters by source branch (URL-encoded BBQL) and notes the OPEN default" {
    stub_curl '{"values":[]}'
    run cmd_pr_list --branch=feature/x
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*q=source.branch.name%3D%22feature%2Fx%22*'
    contains "$output" '*--state=all*'
}

@test "pr list: --branch with --author ANDs both filters, no note with an explicit state" {
    stub_curl '{"values":[]}'
    run cmd_pr_list --branch=b --author=alice --state=all
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*author.username*AND*source.branch.name*'
    not_contains "$output" '*Note:*'
}

@test "pr list: empty --branch= is refused" {
    stub_curl '{"values":[]}'
    run cmd_pr_list --branch=
    [ "$status" -ne 0 ]
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "pr list: --reviewer rejected with helpful message" {
    run cmd_pr_list --reviewer=alice
    [ "$status" -ne 0 ]
    contains "$output" '*not yet supported*'
}

@test "pr list: --author builds BBQL author.username query (URL-encoded)" {
    stub_curl '{"values":[]}' 200
    run cmd_pr_list --author=alice
    [ "$status" -eq 0 ]
    # @uri encoding produces %3D for '=' (full URL-component encoding, not the
    # historical hand-rolled "only space and quote" encoding).
    contains "$(last_curl_call)" '*q=author.username%3D%22alice%22*'
}

@test "pr list: renders pull requests from every page" {
    stub_curl_seq \
        200 '{"values":[{"id":1,"state":"OPEN","title":"First","author":{"display_name":"A"},"source":{"branch":{"name":"one"}},"destination":{"branch":{"name":"main"}}}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests?page=2"}' \
        200 '{"values":[{"id":2,"state":"OPEN","title":"Second","author":{"display_name":"B"},"source":{"branch":{"name":"two"}},"destination":{"branch":{"name":"main"}}}]}'

    run cmd_pr_list
    [ "$status" -eq 0 ]
    contains "$output" '*PR #1*First*PR #2*Second*'
    contains "$(nth_curl_call 2)" '*/pullrequests?page=2*'
}

@test "pr comments: fetches every page and renders newest comments first" {
    stub_curl_seq \
        200 '{"values":[{"id":1,"created_on":"2026-08-20T10:00:00+00:00","user":{"display_name":"Old"},"content":{"raw":"oldest"}},{"id":2,"created_on":"2026-08-21T10:00:00+00:00","user":{"display_name":"Middle"},"content":{"raw":"middle"}}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests/7/comments?page=2"}' \
        200 '{"values":[{"id":5,"created_on":"2026-08-22T10:00:00+00:00","user":{"display_name":"Tie"},"content":{"raw":"same-time-higher-id"}},{"id":3,"created_on":"2026-08-22T10:00:00+00:00","user":{"display_name":"New"},"content":{"raw":"newest"}},{"id":4,"deleted":true,"created_on":"2026-08-23T10:00:00+00:00","user":{"display_name":"Deleted"},"content":{"raw":"hidden"}}]}'

    run cmd_pr_comments 7
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 1)" '*/pullrequests/7/comments?pagelen=100*'
    contains "$(nth_curl_call 2)" '*/pullrequests/7/comments?page=2*'
    contains "$output" '*\[#5\]*same-time-higher-id*\[#3\]*newest*\[#2\]*middle*\[#1\]*oldest*'
    not_contains "$output" '*hidden*'
    local id
    for id in 1 2 3 5; do
        [ "$(printf '%s\n' "$output" | grep -cF "[#$id]")" -eq 1 ]
    done
}

@test "pr comments: marks only resolved threads" {
    stub_curl '{"values":[{"id":1,"created_on":"2026-08-20T10:00:00+00:00","user":{"display_name":"A"},"content":{"raw":"done"},"inline":{"path":"x.ts","to":3},"resolution":{"type":"comment_resolution"}},{"id":2,"created_on":"2026-08-21T10:00:00+00:00","user":{"display_name":"B"},"content":{"raw":"open"},"resolution":null},{"id":3,"created_on":"2026-08-22T10:00:00+00:00","user":{"display_name":"C"},"content":{"raw":"plain"}}]}' 200
    run cmd_pr_comments 7
    [ "$status" -eq 0 ]
    printf '%s\n' "$output" | grep -qxF '[#1] [2026-08-20T10:00] A @ x.ts:3 [resolved]:'
    printf '%s\n' "$output" | grep -qxF '[#2] [2026-08-21T10:00] B:'
    printf '%s\n' "$output" | grep -qxF '[#3] [2026-08-22T10:00] C:'
}

@test "pr resolve: POSTs to the resolve endpoint" {
    stub_curl '{"type":"comment_resolution"}' 200
    run cmd_pr_resolve 7 99
    [ "$status" -eq 0 ]
    [ "$output" = "Comment 99 resolved" ]
    contains "$(last_curl_call)" '*-X POST*-d {}*/pullrequests/7/comments/99/resolve'
}

@test "pr resolve: an already resolved thread fails with Bitbucket's reason" {
    stub_curl '{"error":{"message":"already resolved"}}' 409
    run cmd_pr_resolve 7 99
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 409*already resolved*'
    not_contains "$output" '*Comment 99 resolved*'
}

@test "pr unresolve: sends DELETE to the resolve endpoint" {
    stub_curl_code 204
    run cmd_pr_unresolve 7 99
    [ "$status" -eq 0 ]
    [ "$output" = "Comment 99 reopened" ]
    contains "$(last_curl_call)" '*-X DELETE*/pullrequests/7/comments/99/resolve'
}

@test "pr unresolve: every failure code exits non-zero with its reason" {
    stub_curl_code 404
    run cmd_pr_unresolve 7 99
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 404*not resolved*'
    stub_curl_code 403
    run cmd_pr_unresolve 7 99
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 403*top-level*'
    stub_curl_code 500
    run cmd_pr_unresolve 7 99
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 500*'
}

@test "pr resolve / unresolve: non-numeric ids are refused before any request" {
    stub_curl '{}' 200
    local cmd
    for cmd in cmd_pr_resolve cmd_pr_unresolve; do
        run "$cmd" 7 "../99"
        [ "$status" -ne 0 ]
        run "$cmd" "x" 99
        [ "$status" -ne 0 ]
    done
    [ -z "$(last_curl_call)" ]
}

@test "pr resolve / unresolve: routed, and a missing comment id prints usage" {
    export BB_BASH_WORKSPACE=testws BB_BASH_REPO=testrepo
    stub_curl '{}' 200
    run "$BB_BASH_SCRIPT" pr resolve 7 99
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*-X POST*/comments/99/resolve'
    stub_curl_code 204
    run "$BB_BASH_SCRIPT" pr unresolve 7 99
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*-X DELETE*/comments/99/resolve'
    run "$BB_BASH_SCRIPT" pr resolve 7
    [ "$status" -ne 0 ]
    contains "$output" '*Usage: bbb pr resolve*'
    run "$BB_BASH_SCRIPT" pr unresolve 7
    [ "$status" -ne 0 ]
    contains "$output" '*Usage: bbb pr unresolve*'
}

@test "pagination: refuses an off-repository next URL before sending credentials" {
    stub_curl_seq \
        200 '{"values":[{"id":1}],"next":"https://attacker.example/steal"}'

    run api_get_paged "/pullrequests?pagelen=1"
    [ "$status" -ne 0 ]
    contains "$output" '*outside the current repository*'
    [ -z "$(nth_curl_call 2)" ]
}

@test "pagination: refuses sibling-repository traversal in a next URL" {
    stub_curl_seq \
        200 '{"values":[{"id":1}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/../other/pullrequests?page=2"}'

    run api_get_paged "/pullrequests?pagelen=1"
    [ "$status" -ne 0 ]
    contains "$output" '*changed collection path*'
    [ -z "$(nth_curl_call 2)" ]
}

@test "pagination: refuses encoded traversal in a next URL" {
    stub_curl_seq \
        200 '{"values":[{"id":1}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/%2e%2e/other/pullrequests?page=2"}'

    run api_get_paged "/pullrequests?pagelen=1"
    [ "$status" -ne 0 ]
    contains "$output" '*changed collection path*'
    [ -z "$(nth_curl_call 2)" ]
}

@test "pagination: a later-page API failure is fatal" {
    stub_curl_seq \
        200 '{"values":[{"id":1}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests?page=2"}' \
        500 '{"error":{"message":"page two failed"}}'

    run api_get_paged "/pullrequests?pagelen=1"
    [ "$status" -ne 0 ]
    contains "$output" '*page two failed*'
}

@test "pagination: a later-page transport failure is fatal" {
    stub_curl_then_fail \
        '{"values":[{"id":1}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests?page=2"}' \
        6

    run api_get_paged "/pullrequests?pagelen=1"
    [ "$status" -ne 0 ]
    contains "$output" '*network error contacting Bitbucket*'
    [ "$(wc -l < "$STUB_DIR/.calls" | tr -d ' ')" -eq 2 ]
}

@test "pagination: rejects an invalid page limit before the first request" {
    export BB_BASH_MAX_PAGES=none
    stub_curl_seq

    run api_get_paged "/pullrequests?pagelen=1"
    unset BB_BASH_MAX_PAGES
    [ "$status" -ne 0 ]
    contains "$output" '*BB_BASH_MAX_PAGES must be numeric*'
    [ -z "$(nth_curl_call 1)" ]
}

@test "pagination: rejects a page limit above the safety maximum" {
    export BB_BASH_MAX_PAGES=1001
    stub_curl_seq

    run api_get_paged "/pullrequests?pagelen=1"
    unset BB_BASH_MAX_PAGES
    [ "$status" -ne 0 ]
    contains "$output" '*BB_BASH_MAX_PAGES must be 1-1000*'
    [ -z "$(nth_curl_call 1)" ]
}

@test "pagination: rejects an overflowing numeric page limit" {
    export BB_BASH_MAX_PAGES=18446744073709551617
    stub_curl_seq

    run api_get_paged "/pullrequests?pagelen=1"
    unset BB_BASH_MAX_PAGES
    [ "$status" -ne 0 ]
    contains "$output" '*BB_BASH_MAX_PAGES must be 1-1000*'
    [ -z "$(nth_curl_call 1)" ]
}

@test "pr comments: page safety limit warns instead of silently truncating" {
    export BB_BASH_MAX_PAGES=1
    stub_curl_seq \
        200 '{"values":[{"id":1,"created_on":"2026-08-20T10:00:00+00:00","user":{"display_name":"Only"},"content":{"raw":"fetched"}}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests/7/comments?page=2"}'

    run cmd_pr_comments 7
    unset BB_BASH_MAX_PAGES
    [ "$status" -eq 0 ]
    contains "$output" '*fetched*'
    contains "$output" '*Warning*pagination stopped after 1 page*more results remain*'
    [ -z "$(nth_curl_call 2)" ]
}

@test "pr checks: degrades gracefully when pipelines call returns 403" {
    # Three calls: PR detail, statuses (success), pipelines (403)
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[{"state":"SUCCESSFUL","name":"build","url":"http://ci/1"}]}' \
        403 '{"error":{"message":"scope missing"}}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*PR statuses*'
    contains "$output" '*pass*'
    contains "$output" '*pipelines unavailable*'
}

@test "pr checks: renders external statuses from every page" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[{"state":"SUCCESSFUL","name":"first","url":"http://ci/1"}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pullrequests/42/statuses?page=2"}' \
        200 '{"values":[{"state":"FAILED","name":"second","url":"http://ci/2"}]}' \
        200 '{"values":[]}'

    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*first*second*'
    contains "$(nth_curl_call 3)" '*/pullrequests/42/statuses?page=2*'
}

@test "pr checks: pipelines query carries no ref_name filter" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    # target.ref_name= is not a valid Bitbucket pipelines filter and can never
    # match a PR-triggered pipeline — the query must not carry it.
    not_contains "$(nth_curl_call 3)" '*target.ref_name*'
    contains "$(nth_curl_call 3)" '*sort=-created_on*'
}

@test "pr checks: lists a PR-triggered pipeline (target.source, ref_name null)" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":7,"state":{"name":"COMPLETED","result":{"name":"FAILED"}},"created_on":"2026-07-22T10:00:00+00:00","creator":{"display_name":"Dima"},"target":{"type":"pipeline_pullrequest_target","source":"feature/x","ref_name":null,"commit":{"hash":"abcdef1234567"},"selector":{"type":"pull-requests"}}}]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*#7*'
    contains "$output" '*fail*'
    contains "$output" '*pull-requests*'
    contains "$output" '*abcdef1*'
}

@test "pr checks: lists a branch-triggered pipeline (target.ref_name)" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":9,"state":{"name":"COMPLETED","result":{"name":"SUCCESSFUL"}},"created_on":"2026-07-22T11:00:00+00:00","creator":{"display_name":"Dima"},"target":{"type":"pipeline_ref_target","ref_name":"feature/x","commit":{"hash":"1234567abcdef"},"selector":{"type":"branches"}}}]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*#9*'
    contains "$output" '*pass*'
    contains "$output" '*branches*'
}

@test "pr checks: filters out pipelines from other branches" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":7,"state":{"result":{"name":"FAILED"}},"created_on":"2026-07-22T10:00:00+00:00","creator":{"display_name":"D"},"target":{"source":"feature/x","commit":{"hash":"aaaaaaabbbb"},"selector":{"type":"pull-requests"}}},{"build_number":8,"state":{"result":{"name":"SUCCESSFUL"}},"created_on":"2026-07-22T10:30:00+00:00","creator":{"display_name":"D"},"target":{"ref_name":"main","commit":{"hash":"ccccccceeee"},"selector":{"type":"branches"}}}]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*#7*'
    not_contains "$output" '*#8*'
}

@test "pr checks: matches a PR pipeline by pullrequest.id after a branch rename" {
    # PR #42's source branch was renamed: the pipeline's target.source is the OLD
    # name, so only the .target.pullrequest.id arm can match. Uses the real
    # pipeline_pullrequest_target shape (pullrequest.id, no underscore) verified
    # live — a regression to pull_request.id makes this pipeline invisible.
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/new-name"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":6,"state":{"result":{"name":"SUCCESSFUL"}},"created_on":"2026-07-23T10:00:00+00:00","creator":{"display_name":"D"},"target":{"type":"pipeline_pullrequest_target","source":"feature/old-name","destination":"main","ref_name":null,"commit":{"hash":"abcdef1234567"},"selector":{"type":"pull-requests"},"pullrequest":{"type":"pullrequest","id":42}}}]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*#6*'
    contains "$output" '*pull-requests*'
}

@test "pr checks: hints at the scan window when it comes back full with no match" {
    export BB_BASH_PIPELINE_SCAN=1
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":8,"state":{"result":{"name":"SUCCESSFUL"}},"created_on":"2026-07-22T10:30:00+00:00","creator":{"display_name":"D"},"target":{"ref_name":"main","commit":{"hash":"ccccccceeee"},"selector":{"type":"branches"}}}]}'
    run cmd_pr_checks 42
    unset BB_BASH_PIPELINE_SCAN
    [ "$status" -eq 0 ]
    contains "$output" '*no pipelines for this branch*'
    contains "$output" '*BB_BASH_PIPELINE_SCAN*'
}

@test "pr checks: prints empty-state messages when no statuses or pipelines" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"main"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[]}'
    run cmd_pr_checks 1
    [ "$status" -eq 0 ]
    contains "$output" '*no external statuses*'
    contains "$output" '*no pipelines for this branch*'
}

@test "pr show: rejects non-numeric id" {
    run cmd_pr_show "../etc/passwd"
    [ "$status" -ne 0 ]
    contains "$output" '*PR id must be numeric*'
}

# pr show makes TWO calls — the PR object, then /diffstat. A single-shot
# stub_curl hands the PR body to both, and the second jq then dies on a missing
# .values, so every one of these needs the sequenced stub.
pr_show_body() {
    printf '{"id":7,"title":"T","state":"OPEN","author":{"display_name":"Author A"},
             "source":{"branch":{"name":"src"}},"destination":{"branch":{"name":"main"}},
             "created_on":"2026-08-02","updated_on":"2026-08-02","description":"d",
             "links":{"html":{"href":"http://x"}},"participants":%s}' "$1"
}

@test "pr show: lists assigned reviewers with their states" {
    stub_curl_seq 200 "$(pr_show_body '[
        {"user":{"display_name":"Rev One"},"role":"REVIEWER","approved":true,"state":"approved"},
        {"user":{"display_name":"Rev Two"},"role":"REVIEWER","approved":false,"state":null}]')" \
                  200 '{"values":[]}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$output" '*Reviewers:*Rev One (approved)*'
    contains "$output" '*Rev Two (no response)*'
    # Costs no request of its own: PR object, then diffstat, nothing more.
    contains "$(nth_curl_call 1)" '*/pullrequests/7*'
    contains "$(nth_curl_call 2)" '*diffstat*'
    [ -z "$(nth_curl_call 3)" ]
}

@test "pr show: renders a placeholder when no reviewers are assigned" {
    stub_curl_seq 200 "$(pr_show_body '[]')" 200 '{"values":[]}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$output" '*Reviewers:   (none assigned)*'
    contains "$output" '*Changes requested by: -*'
}

@test "pr show: an unassigned approver is surfaced, not hidden by the REVIEWER filter" {
    # The live case this exists for: Bitbucket files anyone who acts without
    # being assigned under PARTICIPANT, so a REVIEWER-only view would report
    # "no reviewers" on a PR that is already approved.
    stub_curl_seq 200 "$(pr_show_body '[
        {"user":{"display_name":"Rev One"},"role":"REVIEWER","approved":false,"state":null},
        {"user":{"display_name":"Drive By"},"role":"PARTICIPANT","approved":true,"state":"approved"}]')" \
                  200 '{"values":[]}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$output" '*Also approved by: Drive By (not assigned)*'
    # ...and the unassigned approver must NOT be presented as an assigned reviewer.
    not_contains "$output" '*Reviewers:   Drive By*'
}

@test "pr show: requests the diffstat with pagelen=100" {
    stub_curl_seq 200 "$(pr_show_body '[]')" 200 '{"values":[]}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 2)" '*diffstat?pagelen=100*'
}

@test "pr show: warns when the diffstat page is truncated" {
    # Without pagelen the endpoint quietly dropped files off a wide PR and said
    # nothing. A short list is survivable; being told nothing about it is not.
    stub_curl_seq 200 "$(pr_show_body '[]')" \
                  200 '{"values":[{"status":"added","new":{"path":"a"},"lines_added":1,"lines_removed":0}],"next":"http://next"}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$output" '*truncated at 100 files*'
}

@test "pr diff --stat: reads the diffstat and never fetches the full diff" {
    stub_curl '{"values":[{"status":"added","new":{"path":"a.txt"},"lines_added":3,"lines_removed":1}]}' 200
    run cmd_pr_diff 7 --stat
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/pullrequests/7/diffstat?pagelen=100*'
    not_contains "$(last_curl_call)" '*/pullrequests/7/diff *'
}

@test "pr diff --stat: prints the totals line and the file list" {
    stub_curl '{"values":[
        {"status":"added","new":{"path":"a.txt"},"lines_added":3,"lines_removed":1},
        {"status":"removed","old":{"path":"b.txt"},"lines_added":0,"lines_removed":9}]}' 200
    run cmd_pr_diff 7 --stat
    [ "$status" -eq 0 ]
    contains "$output" '*2 files changed, +3 -10*'
    contains "$output" '*a.txt*'
    contains "$output" '*b.txt*'
}

@test "pr diff --stat: a truncated page reports 100+, not a wrong exact count" {
    # The count has to be honest on its own line. A flat "1 files changed" with
    # the correction printed below it is a wrong number with a footnote — worse
    # than the silent truncation this replaces.
    stub_curl '{"values":[{"status":"added","new":{"path":"a.txt"},"lines_added":1,"lines_removed":0}],"next":"http://next"}' 200
    run cmd_pr_diff 7 --stat
    [ "$status" -eq 0 ]
    contains "$output" '*1+ files changed*'
}

@test "pr diff: an unknown flag is rejected" {
    run cmd_pr_diff 7 --stats
    [ "$status" -ne 0 ]
    contains "$output" '*Unknown flag*'
}

@test "pr show: changes_requested is reported whoever raised it" {
    stub_curl_seq 200 "$(pr_show_body '[
        {"user":{"display_name":"Rev One"},"role":"REVIEWER","approved":false,"state":"changes_requested"},
        {"user":{"display_name":"Drive By"},"role":"PARTICIPANT","approved":false,"state":"changes_requested"}]')" \
                  200 '{"values":[]}'
    run cmd_pr_show 7
    [ "$status" -eq 0 ]
    contains "$output" '*Changes requested by: Rev One, Drive By*'
    # The underscore is opened out for reading, not printed raw.
    contains "$output" '*Rev One (changes requested)*'
}

@test "pr approve: rejects non-numeric id in batch" {
    # The stub is load-bearing: without it `curl` is the REAL curl and this unit
    # test silently made a live call to api.bitbucket.org, reaching the second id
    # only because a 401 came back with a body. It failed offline.
    stub_curl '{"user":{"display_name":"alice"}}' 200
    run cmd_pr_approve 5 "../foo" 7
    [ "$status" -ne 0 ]
    contains "$output" '*PR id must be numeric*'
    # Only the valid id reached the API; the batch died on the bad one.
    [ "$(wc -l < "$STUB_DIR/.calls")" -eq 1 ]
}

@test "raw: pretty-prints JSON by default" {
    stub_curl '{"a":1}'
    run cmd_raw "/foo"
    [ "$status" -eq 0 ]
    contains "$output" '*"a": 1*'
}

@test "raw --text: passes a plain-text body through untouched, to the given endpoint" {
    stub_curl 'plain log line
second line'
    run cmd_raw --text "/pipelines/%7Bp%7D/steps/%7Bs%7D/log"
    [ "$status" -eq 0 ]
    contains "$output" '*plain log line*'
    contains "$output" '*second line*'
    # The endpoint must actually reach curl — otherwise this passes on any URL.
    contains "$(last_curl_call)" '*/pipelines/%7Bp%7D/steps/%7Bs%7D/log*'
}

@test "raw: rejects a missing endpoint" {
    run cmd_raw --text
    [ "$status" -ne 0 ]
    contains "$output" '*Usage: bbb raw*'
}

@test "raw-put: sends a PUT carrying the given body" {
    stub_curl '{"id":5,"title":"t"}' 200
    run cmd_raw_put "/pullrequests/5" '{"title":"t"}'
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*-X PUT*'
    contains "$(last_curl_call)" '*{"title":"t"}*'
    contains "$(last_curl_call)" '*/pullrequests/5*'
}

# api_delete is `curl -o /dev/null -w %{http_code}`, so these need
# stub_curl_code — stub_curl would prepend a body and a newline to the status.
@test "raw-delete: reports the status on success" {
    stub_curl_code 204
    run cmd_raw_delete "/pullrequests/5/comments/9"
    [ "$status" -eq 0 ]
    contains "$output" '*Deleted (HTTP 204)*'
    contains "$(last_curl_call)" '*-X DELETE*'
}

@test "raw-delete: dies on a 4xx instead of exiting 0" {
    # The whole point of the verb over pr delete-comment: a script under set -e
    # and an agent reading the exit status must both see the failure without
    # having to parse stdout.
    stub_curl_code 403
    run cmd_raw_delete "/pullrequests/5/comments/9"
    [ "$status" -ne 0 ]
    contains "$output" '*API error (HTTP 403)*'
}

@test "raw-delete: an empty status is fatal, not a silent success" {
    # [[ "" -ge 400 ]] is FALSE, so without the guard a curl that exits 0 while
    # printing nothing would report "Deleted (HTTP )" and exit 0. Same trap
    # documented in api_get.
    #
    # Written inline rather than via stub_curl_code: that helper defaults a null
    # argument back to 204 (${1:-204}), so it cannot express "no output at all".
    cat >"$STUB_DIR/curl" <<EOF
#!/usr/bin/env bash
printf '%s\\n' "\$*" >> "$STUB_DIR/.calls"
EOF
    chmod +x "$STUB_DIR/curl"
    run cmd_raw_delete "/pullrequests/5/comments/9"
    [ "$status" -ne 0 ]
    contains "$output" '*no HTTP status*'
}

@test "raw: adds the missing leading slash to the endpoint" {
    stub_curl '{"a":1}'
    run cmd_raw "pipelines/5"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/repositories/testws/testrepo/pipelines/5*'
    not_contains "$(last_curl_call)" '*testrepopipelines*'
}

@test "raw: rejects a full URL instead of sending credentials to it" {
    stub_curl '{}'
    run cmd_raw "https://example.com/x"
    [ "$status" -ne 0 ]
    contains "$output" '*repository-relative*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "raw-post, raw-put, raw-delete: add the missing leading slash" {
    stub_curl '{"id":1}'
    run cmd_raw_post "pullrequests/5/comments" '{"content":{"raw":"x"}}'
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/testrepo/pullrequests/5/comments*'
    run cmd_raw_put "pullrequests/5" '{"title":"t"}'
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/testrepo/pullrequests/5*'
    stub_curl_code 204
    run cmd_raw_delete "pullrequests/5/comments/9"
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*/testrepo/pullrequests/5/comments/9*'
}

@test "raw-delete: rejects a full URL" {
    stub_curl_code 204
    run cmd_raw_delete "//evil.example/x"
    [ "$status" -ne 0 ]
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "raw --output: writes binary bytes unchanged, NUL included" {
    local fixture="$STUB_DIR/fixture.bin" out="$STUB_DIR/out.bin"
    printf 'A\000B\377\000C' > "$fixture"
    stub_curl_to_file "$fixture" 200
    run cmd_raw --output="$out" "/downloads/file.bin"
    [ "$status" -eq 0 ]
    cmp "$fixture" "$out"
    contains "$output" '*Saved 6 bytes*'
    contains "$(last_curl_call)" '*-L*'
    not_contains "$(last_curl_call)" '*--location-trusted*'
    contains "$(last_curl_call)" '*/testrepo/downloads/file.bin*'
}

@test "raw --output: HTTP error dies and leaves no file behind" {
    local fixture="$STUB_DIR/err.json" out="$STUB_DIR/out.bin"
    printf '{"error":{"message":"not found"}}' > "$fixture"
    stub_curl_to_file "$fixture" 404
    run cmd_raw --output="$out" "/downloads/missing.bin"
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 404*not found*'
    [ ! -e "$out" ]
    [ -z "$(ls "$STUB_DIR" | grep 'out.bin.part')" ]
}

@test "raw --output: refuses to overwrite without --force, overwrites with it" {
    local fixture="$STUB_DIR/fixture.bin" out="$STUB_DIR/out.bin"
    printf 'new' > "$fixture"; printf 'old' > "$out"
    stub_curl_to_file "$fixture" 200
    run cmd_raw --output="$out" "/downloads/f"
    [ "$status" -ne 0 ]
    contains "$output" '*--force*'
    [ "$(cat "$out")" = "old" ]
    run cmd_raw --output="$out" --force "/downloads/f"
    [ "$status" -eq 0 ]
    [ "$(cat "$out")" = "new" ]
}

@test "raw --output: a dangling symlink at the target is refused without --force" {
    local out="$STUB_DIR/link.bin" fixture="$STUB_DIR/fixture.bin"
    printf 'x' > "$fixture"
    ln -s "$STUB_DIR/nowhere" "$out"
    stub_curl_to_file "$fixture" 200
    run cmd_raw --output="$out" "/downloads/f"
    [ "$status" -ne 0 ]
    contains "$output" '*--force*'
    [ -L "$out" ]
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "raw --output: a target that appears during the download is not overwritten" {
    local out="$STUB_DIR/out.bin" fixture="$STUB_DIR/fixture.bin"
    printf 'downloaded' > "$fixture"
    stub_curl_to_file "$fixture" 200 "$out"
    run cmd_raw --output="$out" "/downloads/f"
    [ "$status" -ne 0 ]
    contains "$output" '*appeared during the download*'
    [ "$(cat "$out")" = "raced" ]
    [ -z "$(ls "$STUB_DIR" | grep 'out.bin.part')" ]
}

@test "raw --output: a directory that appears during the download gets nothing inside it" {
    local out="$STUB_DIR/out.bin" fixture="$STUB_DIR/fixture.bin"
    printf 'downloaded' > "$fixture"
    stub_curl_to_file "$fixture" 200 "$out/"
    run cmd_raw --output="$out" "/downloads/f"
    [ "$status" -ne 0 ]
    [ -d "$out" ]
    [ -z "$(ls -A "$out")" ]
    [ -z "$(ls "$STUB_DIR" | grep 'out.bin.part')" ]
}

@test "raw --output: a file name starting with - is written, not parsed as an option" {
    local fixture="$STUB_DIR/fixture.bin"
    printf 'bytes' > "$fixture"
    stub_curl_to_file "$fixture" 200
    cd "$STUB_DIR"
    run cmd_raw --output=-artifact.zip "/downloads/artifact.zip"
    [ "$status" -eq 0 ]
    cmp "$fixture" "$STUB_DIR/-artifact.zip"
}

@test "raw: --text with --output, --force alone, and an empty --output are rejected" {
    stub_curl '{}'
    run cmd_raw --text --output="$STUB_DIR/x" "/f"
    [ "$status" -ne 0 ]
    contains "$output" '*cannot be combined*'
    run cmd_raw --force "/f"
    [ "$status" -ne 0 ]
    contains "$output" '*only applies to --output*'
    run cmd_raw --output= "/f"
    [ "$status" -ne 0 ]
    contains "$output" '*requires a file path*'
    [ ! -s "$STUB_DIR/.calls" ]
}

@test "raw --output: transport failure dies and leaves no file behind" {
    local out="$STUB_DIR/out.bin"
    stub_curl_fail 6
    run cmd_raw --output="$out" "/downloads/f"
    [ "$status" -ne 0 ]
    contains "$output" '*network error*'
    [ ! -e "$out" ]
}

@test "pipeline log: URL-encodes braced UUIDs in path segments" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"name":"COMPLETED","result":{"name":"FAILED"}}}]}' \
        200 'step log body'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 2)" '*%7Bp-1%7D*'
    contains "$(nth_curl_call 3)" '*%7Bs-1%7D*'
    contains "$output" '*step log body*'
    # The steps endpoint must carry an explicit pagelen — its default of 10
    # would silently make "last step" the tenth on a longer pipeline.
    contains "$(nth_curl_call 2)" '*pagelen=100*'
}

@test "pipeline log: falls back to a list scan when direct lookup fails" {
    stub_curl_seq \
        404 '{"error":{"message":"not found"}}' \
        200 '{"values":[{"build_number":7,"uuid":"{p-1}"}]}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"result":{"name":"FAILED"}}}]}' \
        200 'scanned log'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*scanned log*'
}

@test "pipeline log: a non-JSON direct-lookup body dies cleanly, no raw jq error" {
    stub_curl_seq 200 '<html>Internal Server Error</html>'
    run cmd_pipeline_log 7
    [ "$status" -ne 0 ]
    contains "$output" '*unexpected (non-JSON) response*'
    not_contains "$output" '*jq: parse error*'
}

@test "pipeline log: picks the first failed step, not merely the last one" {
    # The failing step must NOT be last, or select(fail)[0] and the [-1] fallback
    # return the same element and this test cannot fail.
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Test","state":{"result":{"name":"FAILED"}}},{"uuid":"{s-2}","name":"Deploy","state":{"result":{"name":"SUCCESSFUL"}}}]}' \
        200 'failing test output'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Test" \[fail\]*'
    contains "$(nth_curl_call 3)" '*%7Bs-1%7D*'
    not_contains "$(nth_curl_call 3)" '*%7Bs-2%7D*'
}

@test "pipeline log: selects a failed step from a later page" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Setup","state":{"result":{"name":"SUCCESSFUL"}}}],"next":"https://api.bitbucket.org/2.0/repositories/testws/testrepo/pipelines/%7Bp-1%7D/steps/?page=2"}' \
        200 '{"values":[{"uuid":"{s-2}","name":"Test","state":{"result":{"name":"FAILED"}}}]}' \
        200 'later-page failure'

    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Test" \[fail\]*later-page failure*'
    contains "$(nth_curl_call 3)" '*/pipelines/%7Bp-1%7D/steps/?page=2*'
    contains "$(nth_curl_call 4)" '*%7Bs-2%7D*'
}

@test "pipeline log: an ERROR step counts as failed (norm vocabulary, not literal FAILED)" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Compile","state":{"result":{"name":"ERROR"}}},{"uuid":"{s-2}","name":"Cleanup","state":{"result":{"name":"SUCCESSFUL"}}}]}' \
        200 'compiler error output'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Compile" \[fail\]*'
    contains "$(nth_curl_call 3)" '*%7Bs-1%7D*'
}

@test "pipeline log: a FAILURE step counts as failed too" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Lint","state":{"result":{"name":"FAILURE"}}},{"uuid":"{s-2}","name":"Deploy","state":{"result":{"name":"SUCCESSFUL"}}}]}' \
        200 'lint output'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Lint" \[fail\]*'
}

@test "pipeline log: falls back to the last step when nothing failed" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Setup","state":{"result":{"name":"SUCCESSFUL"}}},{"uuid":"{s-2}","name":"Deploy","state":{"result":{"name":"SUCCESSFUL"}}}]}' \
        200 'last step log'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Deploy" \[pass\]*'
    contains "$(nth_curl_call 3)" '*%7Bs-2%7D*'
}

@test "pipeline log: a step with no state does not abort jq" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Mystery"}]}' \
        200 'the log'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*step "Mystery" \[unknown\]*'
    contains "$output" '*the log*'
    not_contains "$output" '*explode input*'
}

@test "pipeline log: a still-running step says so instead of 404ing mid-output" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"name":"IN_PROGRESS"}}]}'
    run cmd_pipeline_log 7
    [ "$status" -ne 0 ]
    contains "$output" '*still running*'
}

@test "pipeline log: a direct lookup returning a different build is rejected" {
    # /pipelines/<build#> is not guaranteed to interpret a build number; if it
    # answers with another pipeline we must not label its log as the one asked for.
    stub_curl_seq \
        200 '{"uuid":"{p-99}","build_number":99}' \
        200 '{"values":[{"build_number":7,"uuid":"{p-7}"}]}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"result":{"name":"FAILED"}}}]}' \
        200 'correct log'
    run cmd_pipeline_log 7
    [ "$status" -eq 0 ]
    contains "$output" '*correct log*'
    contains "$(nth_curl_call 3)" '*%7Bp-7%7D*'
    not_contains "$(nth_curl_call 3)" '*%7Bp-99%7D*'
}

@test "pipeline log: --step= with no value is rejected" {
    run cmd_pipeline_log 7 --step=
    [ "$status" -ne 0 ]
    contains "$output" '*requires a value*'
}

@test "pipeline log: --step=2 selects the second step (1-based)" {
    # Step 3 is the failing one, so an implementation that ignored --step and
    # fell back to first-failed would land on {s-3} and fail this test.
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"A","state":{"result":{"name":"SUCCESSFUL"}}},{"uuid":"{s-2}","name":"B","state":{"result":{"name":"SUCCESSFUL"}}},{"uuid":"{s-3}","name":"C","state":{"result":{"name":"FAILED"}}}]}' \
        200 'second step log'
    run cmd_pipeline_log 7 --step=2
    [ "$status" -eq 0 ]
    contains "$output" '*step "B" \[pass\]*'
    contains "$(nth_curl_call 3)" '*%7Bs-2%7D*'
    not_contains "$(nth_curl_call 3)" '*%7Bs-3%7D*'
}

@test "pr logs: --step=2 selects the second step (1-based)" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[{"build_number":7,"uuid":"{p-7}","target":{"source":"feature/x"}}]}' \
        200 '{"values":[{"uuid":"{s-1}","name":"A","state":{"result":{"name":"SUCCESSFUL"}}},{"uuid":"{s-2}","name":"B","state":{"result":{"name":"FAILED"}}}]}' \
        200 'second step log'
    run cmd_pr_logs 42 --step=2
    [ "$status" -eq 0 ]
    contains "$output" '*step "B" \[fail\]*'
    contains "$(nth_curl_call 4)" '*%7Bs-2%7D*'
}

@test "pipeline log: --step past the end is rejected with a clear message" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"A","state":{"result":{"name":"SUCCESSFUL"}}}]}'
    run cmd_pipeline_log 7 --step=99
    [ "$status" -ne 0 ]
    contains "$output" '*Step 99 not found*'
}

@test "pipeline log: a 500 on the list scan is not reported as a scope problem" {
    # Direct lookup 404s, fallback scan 500s. The message must surface the
    # server's error, not assert a missing token scope.
    stub_curl_seq \
        404 '{"error":{"message":"not found"}}' \
        500 '{"error":{"message":"Internal server error"}}'
    run cmd_pipeline_log 7
    [ "$status" -ne 0 ]
    contains "$output" '*Internal server error*'
    not_contains "$output" '*read:pipeline scope*'
}

@test "pipeline log: --step=0 is rejected, not silently the last step" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Setup","state":{"result":{"name":"SUCCESSFUL"}}},{"uuid":"{s-2}","name":"Test","state":{"result":{"name":"FAILED"}}}]}'
    run cmd_pipeline_log 7 --step=0
    [ "$status" -ne 0 ]
    contains "$output" '*--step must be 1 or greater*'
}

@test "pipeline log: rejects a non-numeric build number" {
    run cmd_pipeline_log "../etc/passwd"
    [ "$status" -ne 0 ]
    contains "$output" '*build number must be numeric*'
}

@test "pr logs: resolves the newest matching pipeline for the PR" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[{"build_number":7,"uuid":"{p-7}","target":{"source":"feature/x"}}]}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"result":{"name":"FAILED"}}}]}' \
        200 'pr log body'
    run cmd_pr_logs 42
    [ "$status" -eq 0 ]
    contains "$output" '*PR 42 pipeline #7*'
    contains "$output" '*pr log body*'
}

@test "pr checks: a non-numeric BB_BASH_PIPELINE_SCAN is fatal, not a scope problem" {
    export BB_BASH_PIPELINE_SCAN=abc
    # Queue nothing: validation must happen before any request goes out, and
    # stub_curl_seq exits 99 on exhaustion, so an empty queue is the assertion.
    stub_curl_seq
    run cmd_pr_checks 42
    unset BB_BASH_PIPELINE_SCAN
    [ "$status" -ne 0 ]
    contains "$output" '*BB_BASH_PIPELINE_SCAN must be numeric*'
    not_contains "$output" '*read:pipeline scope*'
}

@test "pr checks: a scan window above Bitbucket's pagelen cap is rejected" {
    export BB_BASH_PIPELINE_SCAN=500
    stub_curl_seq
    run cmd_pr_checks 42
    unset BB_BASH_PIPELINE_SCAN
    [ "$status" -ne 0 ]
    contains "$output" '*must be 1-100*'
}

@test "pr checks: an octal-looking scan window does not slip past the cap" {
    # 0144 is octal 100 to [[ ]], so a naive check would accept it and then
    # ship literal pagelen=0144. It must be rejected, not silently truncated.
    export BB_BASH_PIPELINE_SCAN=0144
    stub_curl_seq
    run cmd_pr_checks 42
    unset BB_BASH_PIPELINE_SCAN
    [ "$status" -ne 0 ]
    contains "$output" '*must be 1-100*'
}

@test "pr checks: a tag sharing the branch name is not reported as a branch build" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"v1.2.0"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[{"build_number":9,"state":{"result":{"name":"SUCCESSFUL"}},"created_on":"2026-07-22T11:00:00+00:00","creator":{"display_name":"D"},"target":{"ref_type":"TAG","ref_name":"v1.2.0","commit":{"hash":"1234567aaaa"},"selector":{"type":"branches"}}}]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$output" '*no pipelines for this branch*'
    not_contains "$output" '*#9*'
}

@test "pr checks: default scan window reaches the query" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}' \
        200 '{"values":[]}'
    run cmd_pr_checks 42
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 3)" '*pagelen=20*'
}

@test "pr logs: picks the newest match, sorted locally not by API order" {
    # Values deliberately out of created_on order: #9 is newer but listed second.
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[{"build_number":7,"uuid":"{p-7}","created_on":"2026-07-22T10:00:00+00:00","target":{"source":"feature/x"}},{"build_number":9,"uuid":"{p-9}","created_on":"2026-07-22T18:00:00+00:00","target":{"source":"feature/x"}}]}' \
        200 '{"values":[{"uuid":"{s-1}","name":"Build","state":{"result":{"name":"FAILED"}}}]}' \
        200 'newest log'
    run cmd_pr_logs 42
    [ "$status" -eq 0 ]
    contains "$output" '*pipeline #9*'
    contains "$(nth_curl_call 3)" '*%7Bp-9%7D*'
}

@test "raw: a trailing --text is rejected, not silently dropped" {
    run cmd_raw "/foo" --text
    [ "$status" -ne 0 ]
    contains "$output" '*Unexpected argument*'
}

@test "pr logs: dies clearly when the PR has no pipelines" {
    stub_curl_seq \
        200 '{"source":{"branch":{"name":"feature/x"}}}' \
        200 '{"values":[]}'
    run cmd_pr_logs 42
    [ "$status" -ne 0 ]
    contains "$output" '*No pipelines found for PR 42*'
}
