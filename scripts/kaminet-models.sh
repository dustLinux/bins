#!/bin/sh
# kaminet-models.sh - list / rotate / test all Kaminet models (POSIX sh)
# Requires: opencode (native), KAMINET_API_KEY in env (GitHub Secret in CI)
set -eu

# GitHub runners do not always export TMPDIR; `set -u` would abort every test.
: "${TMPDIR:=/tmp}"
export TMPDIR

MODELS="
auto
gemma-4-26b
voxtral-small-latest
qwen4-35b-a3b
mistral-code-fim-latest
mistral-code-latest
ministral-8b-latest
codestral-latest
ministral-14b-latest
nemotron-3-nano-omni
deepseek-v4.1-flash-1017
stepaudio-2.5-chat
subq-savant-latest
nemotron-3-ultra
gpt-oss-20b
nemotron-3.5-lightning
nemotron-3.5-super-vl
step-gui
glm-5.4
spark-x2.6-1.7b
gpt-5.6-terra
gpt-6.2-sol
claude-fable-5.2
claude-opus-5.5
grok-chat-fast
glm-5.3-flash
gpt-6.3-astra
kimi-k3.1-pro
"

list_models() {
    printf '%s\n' "$MODELS" | sed '/^$/d'
}

model_count() {
    list_models | wc -l | tr -d ' '
}

# Round-robin. In CI set BINS_ROTATION_SEED (e.g. github.run_number / issue number).
# Locally a state file under TMPDIR keeps rotating between invocations.
pick_index() {
    _n="$(model_count)"
    _seed="${BINS_ROTATION_SEED:-}"
    if [ -z "$_seed" ]; then
        _state="${TMPDIR:-/tmp}/bins-kaminet-rotation"
        if [ -f "$_state" ]; then
            _seed="$(cat "$_state" 2>/dev/null || echo 0)"
        else
            _seed=0
        fi
        _next=$((_seed + 1))
        printf '%s\n' "$_next" > "$_state"
    fi
    _idx=$((_seed % _n))
    printf '%s\n' "$_idx"
}

model_at() {
    list_models | sed -n "$(( $1 + 1 ))p"
}

usage() {
    cat <<EOF
Usage: $0 <command>

Commands:
  list          Print all model IDs (one per line)
  count         Print number of models
  next          Print next model in round-robin as provider/model
  current       Print model selected by current seed as provider/model
  test-one      Smoke-test the current model with opencode
  test-all      Smoke-test EVERY model sequentially, write kaminet-model-report.md

Env:
  KAMINET_API_KEY        API key (GitHub Secret: KAMINET_API_KEY)
  BINS_ROTATION_SEED     Rotation seed (CI: github.run_number)
  BINS_OPCODE_BIN        opencode binary (default: \$HOME/.opencode/bin/opencode)
  BINS_TEST_TIMEOUT      Seconds per model (default: 60)
EOF
}

opencode_bin() {
    if [ -n "${BINS_OPCODE_BIN:-}" ]; then
        printf '%s\n' "$BINS_OPCODE_BIN"
    elif [ -x "$HOME/.opencode/bin/opencode" ]; then
        printf '%s\n' "$HOME/.opencode/bin/opencode"
    else
        command -v opencode
    fi
}

smoke_one() {
    _m="$1"
    _oc="$(opencode_bin)"
    _to="${BINS_TEST_TIMEOUT:-60}"
    _out="$TMPDIR/kaminet-${_m}.out"
    if [ -z "${KAMINET_API_KEY:-}" ]; then
        printf 'FAIL (no KAMINET_API_KEY)\n'
        return 1
    fi
    if timeout "$_to" "$_oc" run --standalone -m "kaminet/$_m" \
        'Reply with exactly: OK' > "$_out" 2>&1; then
        printf 'OK\n'
    else
        _err="$(head -n 3 "$_out" 2>/dev/null | tr "\n" " " | cut -c1-160)"
        if [ -z "$_err" ]; then _err="$(tail -n 1 "$_out" 2>/dev/null || true)"; fi
        printf 'FAIL (%s)\n' "$_err"
        return 1
    fi
}

cmd_test_one() {
    _m="$(model_at "$(pick_index)")"
    printf 'model: kaminet/%s\n' "$_m"
    smoke_one "$_m"
}

cmd_test_all() {
    [ -n "${KAMINET_API_KEY:-}" ] || { echo "KAMINET_API_KEY required" >&2; exit 2; }
    _report="${BINS_REPORT:-kaminet-model-report.md}"
    _date="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    {
        echo "# Kaminet model test report"
        echo
        echo "Generated: $_date"
        echo
        echo "| Model | Result |"
        echo "|---|---|"
    } > "$_report"
    _ok=0; _fail=0; _outage=0
    for _m in $(list_models); do
        printf 'testing %-30s ... ' "$_m"
        _res="$(smoke_one "$_m")" || true
        printf '%s\n' "$_res"
        printf '| kaminet/%s | %s |\n' "$_m" "$_res" >> "$_report"
        case "$_res" in
            OK*) _ok=$((_ok+1)); _outage=0 ;;
            *) _fail=$((_fail+1)) ;;
        esac
        case "$_res" in
            *'Нет рабочих провайдеров'*) _outage=$((_outage+1)) ;;
            *) _outage=0 ;;
        esac
        if [ "$_outage" -ge 3 ]; then
            echo "Stopping early: provider outage (3 models in a row)." >> "$_report"
            echo "Stopped early: provider outage." >&2
            break
        fi
    done
    {
        echo
        echo "Summary: ok=$_ok fail=$_fail"
    } >> "$_report"
    echo "Report: $_report (ok=$_ok fail=$_fail)"
    [ "$_fail" -eq 0 ]
}

case "${1:-}" in
    list) list_models ;;
    count) model_count ;;
    next) printf 'kaminet/%s\n' "$(model_at "$(pick_index)")" ;;
    current) printf 'kaminet/%s\n' "$(model_at "$(cat "${TMPDIR:-/tmp}/bins-kaminet-rotation" 2>/dev/null || echo 0)")" ;;
    test-one) cmd_test_one ;;
    test-all) cmd_test_all ;;
    -h|--help|help|'') usage ;;
    *) usage >&2; exit 2 ;;
esac
