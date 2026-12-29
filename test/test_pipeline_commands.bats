#!/usr/bin/env bats

load test_helper

setup() {
    stub_paths
    load_bbb
    SHA=ce5b7431602f7cbba007062eeb55225c6e18e956
}

teardown() {
    stub_paths_teardown
}

# The JSON body of the Nth curl call: api_post_once passes -d right before the URL.
sent_body() {
    nth_curl_call "$1" | sed 's/^.* -d \(.*\) https:.*$/\1/'
}

calls() {
    wc -l < "$STUB_DIR/.calls" | tr -d ' '
}

# pipeline_json <name> <branch> <sha>
pipeline_json() {
    printf '{"uuid":"{p-1}","build_number":2740,"state":{"name":"PENDING"},"created_on":"2026-12-28T10:00:00.123Z","target":{"type":"pipeline_ref_target","ref_type":"branch","ref_name":"%s","selector":{"type":"custom","pattern":"%s"},"commit":{"hash":"%s"}}}' "$2" "$1" "$3"
}

stub_run() {
    stub_curl_seq 201 '{"uuid":"{p-1}","build_number":2740}' 200 "$(pipeline_json "$@")"
}

@test "pipeline run: sends the exact body, reads the run back, ends with build=" {
    stub_run full-tests dev "$SHA"
    run cmd_pipeline_run full-tests
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 1)" '*-X POST*/repositories/testws/testrepo/pipelines/'
    [ "$(sent_body 1)" = '{"target":{"type":"pipeline_ref_target","ref_type":"branch","ref_name":"dev","selector":{"type":"custom","pattern":"full-tests"}}}' ]
    contains "$(nth_curl_call 2)" '*/pipelines/%7Bp-1%7D'
    [ "$(calls)" -eq 2 ]
    contains "$output" '*#2740*full-tests*dev*'"$SHA"'*running*https://bitbucket.org/testws/testrepo/pipelines/results/2740*'
    [ "$(printf '%s\n' "$output" | tail -n1)" = "build=2740" ]
}

@test "pipeline run: --commit and --branch reach the target" {
    stub_run p0 feature/x "$SHA"
    run cmd_pipeline_run --branch=feature/x p0 --commit="$SHA"
    [ "$status" -eq 0 ]
    [ "$(sent_body 1)" = '{"target":{"type":"pipeline_ref_target","ref_type":"branch","ref_name":"feature/x","selector":{"type":"custom","pattern":"p0"},"commit":{"type":"commit","hash":"'"$SHA"'"}}}' ]
}

@test "pipeline run: variables keep order, empty values, =, quotes and spaces" {
    run cmd_pipeline_run p0 --dry-run --var=A=dev --var=EMPTY= --var=EQ=a=b=c --var='Q=say "hi" $HOME \ it'"'"'s'
    [ "$status" -eq 0 ]
    local want='[{"key":"A","value":"dev"},{"key":"EMPTY","value":""},{"key":"EQ","value":"a=b=c"},{"key":"Q","value":"say \"hi\" $HOME \\ it'"'"'s"}]'
    [ "$(printf '%s' "$output" | jq -c '.variables')" = "$want" ]
}

@test "pipeline run: two variables are sent in the request" {
    stub_run full-tests dev "$SHA"
    run cmd_pipeline_run full-tests --var=ONE=1 --var=TWO=2
    [ "$status" -eq 0 ]
    [ "$(sent_body 1 | jq -c '.variables')" = '[{"key":"ONE","value":"1"},{"key":"TWO","value":"2"}]' ]
}

@test "pipeline run: --dry-run sends nothing" {
    stub_curl '{}' 200
    run cmd_pipeline_run full-tests --dry-run
    [ "$status" -eq 0 ]
    [ "$(printf '%s' "$output" | jq -r '.target.selector.pattern')" = "full-tests" ]
    [ "$(calls)" -eq 0 ]
}

@test "pipeline run: bad arguments are refused before any request" {
    stub_curl '{}' 200
    local args
    for args in '' 'one two' 'p0 --var=NOEQUALS' 'p0 --var==x' 'p0 --var=A=1 --var=A=2' \
        'p0 --branch=' 'p0 --branch dev' 'p0 --commit=abc123' 'p0 --commit=' 'p0 --nope=1' 'p0 --dry-run=1'; do
        # shellcheck disable=SC2086
        run cmd_pipeline_run $args
        [ "$status" -ne 0 ] || { echo "accepted: $args" >&2; return 1; }
    done
    [ "$(calls)" -eq 0 ]
    run cmd_pipeline_run one two
    contains "$output" "*Exactly one pipeline name*'one'*'two'*"
}

@test "pipeline run: 401 and 403 name the missing right, not the token" {
    local code
    for code in 401 403; do
        stub_curl '{"error":{"message":"denied"}}' "$code"
        run cmd_pipeline_run p0
        [ "$status" -ne 0 ]
        contains "$output" '*no right to start pipelines*write:pipeline:bitbucket*denied*'
        not_contains "$output" '*test-token*'
        not_contains "$output" '*build=*'
    done
    [ "$(calls)" -eq 2 ]
}

@test "pipeline run: a refused pipeline is reported with its name" {
    stub_curl '{"error":{"message":"Bad request","detail":"no such selector"}}' 400
    run cmd_pipeline_run no-such
    [ "$status" -ne 0 ]
    contains "$output" "*'no-such'*'dev'*HTTP 400*Bad request - no such selector*"
}

@test "pipeline run: a timeout sends exactly one POST and says the result is unknown" {
    stub_curl_fail 28
    run cmd_pipeline_run p0
    [ "$status" -ne 0 ]
    [ "$(calls)" -eq 1 ]
    contains "$output" '*unknown whether the pipeline started*bbb pipeline list*'
}

@test "pipeline run: a 5xx sends exactly one POST and says the result is unknown" {
    stub_curl '<html>bad gateway</html>' 502
    run cmd_pipeline_run p0
    [ "$status" -ne 0 ]
    [ "$(calls)" -eq 1 ]
    contains "$output" '*HTTP 502*unknown whether*'
}

@test "pipeline run: a retry setting in the user's curl config cannot repeat the POST" {
    stub_curl_fail 28
    run cmd_pipeline_run p0
    contains "$(last_curl_call)" '*--retry 0 *'
}

@test "pipeline run: no connection means nothing was started" {
    stub_curl_fail 6
    run cmd_pipeline_run p0
    [ "$status" -ne 0 ]
    contains "$output" '*nothing was started*'
}

@test "pipeline run: a 2xx without a build number is unknown, not success" {
    stub_curl 'not json' 200
    run cmd_pipeline_run p0
    [ "$status" -ne 0 ]
    [ "$(calls)" -eq 1 ]
    contains "$output" '*no build number*unknown whether*'
}

@test "pipeline run: a name, branch or commit mismatch exits non-zero and keeps build=" {
    local other=0000000000000000000000000000000000000000 got
    for got in "other dev $SHA|pipeline name" "p0 main $SHA|branch" "p0 dev $other|commit"; do
        # shellcheck disable=SC2086
        stub_run ${got%%|*}
        run cmd_pipeline_run p0 --commit="$SHA"
        [ "$status" -ne 0 ]
        contains "$output" "*not what was asked*${got#*|}: asked for*"
        [ "$(printf '%s\n' "$output" | tail -n1)" = "build=2740" ]
    done
}

@test "pipeline run: a failed read-back exits non-zero, keeps build=, and does not repeat the POST" {
    stub_curl_seq 201 '{"uuid":"{p-1}","build_number":2740}' 500 '{}'
    run cmd_pipeline_run p0
    [ "$status" -ne 0 ]
    contains "$output" '*#2740 started*could not be read back*'
    [ "$(printf '%s\n' "$output" | tail -n1)" = "build=2740" ]
    [ "$(grep -c -- '-X POST' "$STUB_DIR/.calls")" -eq 1 ]
}

LIST_BODY='{"values":[
 {"build_number":1,"created_on":"2026-12-28T08:00:00Z","state":{"name":"COMPLETED","result":{"name":"FAILED"}},"creator":{"display_name":"A"},"target":{"ref_name":"dev","ref_type":"branch","selector":{"type":"custom","pattern":"p0"},"commit":{"hash":"aaaaaaaaaa"}}},
 {"build_number":3,"created_on":"2026-12-28T10:00:00Z","state":{"name":"IN_PROGRESS"},"creator":{"display_name":"B"},"target":{"source":"dev","selector":{"type":"pull-requests","pattern":"**"},"commit":{"hash":"bbbbbbbbbb"}}},
 {"build_number":2,"created_on":"2026-12-28T09:00:00Z","state":{},"target":{"ref_name":"main","ref_type":"branch","selector":{"type":"default"}}},
 {"build_number":4,"created_on":"2026-12-28T11:00:00Z","target":{"ref_name":"dev","ref_type":"TAG","selector":{"type":"tags"}}}]}'

@test "pipeline list: newest first, tolerates missing fields" {
    stub_curl "$LIST_BODY" 200
    run cmd_pipeline_list --limit=3
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*pagelen=3'
    [ "$(printf '%s\n' "$output" | cut -d' ' -f1 | tr '\n' ' ')" = "#4 #3 #2 " ]
}

@test "pipeline list: --branch and --name filter client-side" {
    stub_curl "$LIST_BODY" 200
    run cmd_pipeline_list --branch=dev
    [ "$status" -eq 0 ]
    contains "$(last_curl_call)" '*pagelen=100'
    [ "$(printf '%s\n' "$output" | cut -d' ' -f1 | tr '\n' ' ')" = "#3 #1 " ]
    run cmd_pipeline_list --name=p0
    [ "$output" = "#1 [fail] 2026-12-28T08:00 - p0 (custom) on dev @ aaaaaaa by A" ]
    run cmd_pipeline_list --name=none
    [ "$output" = "No pipelines found." ]
}

@test "pipeline list: says when the search window was full" {
    stub_curl "$(jq -nc '{values: [range(100) | {build_number: ., target: {ref_name: "main"}}]}')" 200
    run cmd_pipeline_list --branch=dev
    [ "$status" -eq 0 ]
    contains "$output" '*No pipelines found.*only the 100 most recent*'
}

@test "pipeline list: refuses a bad limit, an empty value and a positional argument" {
    stub_curl '{}' 200
    local arg
    for arg in --limit=0 --limit=101 --limit=x --limit= --branch= --name= dev; do
        run cmd_pipeline_list "$arg"
        [ "$status" -ne 0 ]
    done
    [ "$(calls)" -eq 0 ]
}

@test "pipeline show: prints state, steps and durations" {
    stub_curl_seq \
        200 '{"uuid":"{p-1}","build_number":7,"state":{"name":"COMPLETED","result":{"name":"FAILED"}},"created_on":"2026-12-28T10:00:00.900Z","completed_on":"2026-12-28T11:02:05Z","target":{"ref_name":"dev","selector":{"type":"custom","pattern":"p0"},"commit":{"hash":"abc"}}}' \
        200 '{"values":[{"name":"Build","started_on":"2026-12-28T10:00:00Z","completed_on":"2026-12-28T10:01:05.5Z","state":{"result":{"name":"SUCCESSFUL"}}},{"name":"Test","started_on":"2026-12-28T10:01:00Z","state":{"name":"IN_PROGRESS"}},{"state":{"name":"PENDING"}}]}'
    run cmd_pipeline_show 7
    [ "$status" -eq 0 ]
    contains "$(nth_curl_call 2)" '*/pipelines/%7Bp-1%7D/steps/*'
    contains "$output" '*Pipeline #7 \[fail\]*p0 (custom)*dev*Duration: 62m 5s*results/7*'
    contains "$output" '*1. \[pass\] Build - 1m 5s*2. \[running\] Test - not finished*3. \[running\] (unnamed) - not started*'
}

@test "pipeline show: an unknown build fails clearly" {
    stub_curl_seq 404 '{}' 200 '{"values":[]}'
    run cmd_pipeline_show 7
    [ "$status" -ne 0 ]
    contains "$output" '*Pipeline #7 not found*'
}

RUNNING='{"uuid":"{p-1}","build_number":7,"state":{"name":"IN_PROGRESS"}}'
STOPPED='{"uuid":"{p-1}","build_number":7,"state":{"name":"COMPLETED","result":{"name":"STOPPED"}}}'

@test "pipeline stop: one POST to stopPipeline by uuid, then the state read back" {
    stub_curl_seq 200 "$RUNNING" 204 '' 200 "$STOPPED"
    export BB_BASH_WORKSPACE=testws BB_BASH_REPO=testrepo
    run "$BB_BASH_SCRIPT" pipeline stop 7
    [ "$status" -eq 0 ]
    [ "$output" = "Pipeline #7: stop requested, state now: stopped" ]
    contains "$(nth_curl_call 2)" '*-X POST*/pipelines/%7Bp-1%7D/stopPipeline'
    [ "$(grep -c -- '-X POST' "$STUB_DIR/.calls")" -eq 1 ]
}

@test "pipeline stop: still running or unreadable afterwards is not claimed as stopped" {
    stub_curl_seq 200 "$RUNNING" 204 '' 200 "$RUNNING"
    run cmd_pipeline_stop 7
    [ "$status" -eq 0 ]
    contains "$output" '*state now: running'
    stub_curl_seq 200 "$RUNNING" 204 '' 500 '{}'
    run cmd_pipeline_stop 7
    [ "$status" -eq 0 ]
    contains "$output" '*could not be read back'
}

@test "pipeline stop: a finished or unknown pipeline sends no POST" {
    stub_curl "$STOPPED" 200
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*#7 has already finished \[stopped\]*'
    stub_curl_seq 404 '{}' 200 '{"values":[]}'
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*#7 not found*'
    run cmd_pipeline_stop
    [ "$status" -ne 0 ]
    run cmd_pipeline_stop 7 8
    [ "$status" -ne 0 ]
    run cmd_pipeline_stop ../7
    [ "$status" -ne 0 ]
    [ "$(grep -c -- '-X POST' "$STUB_DIR/.calls")" -eq 0 ]
}

@test "pipeline stop: refusals exit non-zero with the reason" {
    stub_curl_seq 200 "$RUNNING" 403 '{"error":{"message":"denied"}}'
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*no right to stop pipelines*write:pipeline:bitbucket*denied*'
    stub_curl_seq 200 "$RUNNING" 400 '{"error":{"message":"completed"}}'
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 400*completed*just finished*'
    stub_curl_seq 200 "$RUNNING" 500 'oops'
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*HTTP 500*'
    stub_curl_then_fail "$RUNNING" 28
    run cmd_pipeline_stop 7
    [ "$status" -ne 0 ]
    contains "$output" '*unknown whether pipeline #7 is stopping*'
}

@test "pipeline group: run, list and show are routed, and the group has help" {
    export BB_BASH_WORKSPACE=testws BB_BASH_REPO=testrepo
    run "$BB_BASH_SCRIPT" pipeline run p0 --dry-run
    [ "$status" -eq 0 ]
    contains "$output" '{"target":*"p0"*'
    stub_curl '{"values":[]}' 200
    run "$BB_BASH_SCRIPT" pipeline list
    [ "$status" -eq 0 ]
    run "$BB_BASH_SCRIPT" pipeline show
    [ "$status" -ne 0 ]
    contains "$output" '*Usage: bbb pipeline show*'
    # A failed run must reach the shell as a failure through main().
    stub_run other dev "$SHA"
    run "$BB_BASH_SCRIPT" pipeline run p0
    [ "$status" -ne 0 ]
    run "$BB_BASH_SCRIPT" help pipeline
    [ "$status" -eq 0 ]
    contains "$output" '*pipeline run*pipeline list*pipeline show*pipeline stop*pipeline log*'
    run "$BB_BASH_SCRIPT" help pipeline run
    contains "$output" '*Do not pass secrets*'
}
