#!/usr/bin/env bash
set -euo pipefail

EVALUATION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
METAMO_DIR="$(cd "$EVALUATION_DIR/../../.." && pwd)"
RESULTS_DIR="${SCALING_RESULTS_DIR:-$EVALUATION_DIR/results/scaling_runtime}"
REPEATS="${SCALING_REPEATS:-3}"
MAX_SECONDS="${SCALING_MAX_SECONDS:-30}"
read -r -a CASES <<< "${SCALING_CASES:-distractors:0 distractors:8 distractors:32 branching:2 branching:4 branching:8}"
read -r -a POLICIES <<< "${SCALING_POLICIES:-defaultDynamic defaultFixed thresholdDynamic thresholdFixed confidenceFirst queryRelevance}"
read -r -a ORDERS <<< "${SCALING_ORDERS:-original reversed}"

cd "$METAMO_DIR"
RESULTS_DIR="$(realpath -m "$RESULTS_DIR")"
case "$RESULTS_DIR" in "$METAMO_DIR"/*) ;; *) echo "Results must stay inside MetaMo." >&2; exit 1 ;; esac
[[ "$REPEATS" =~ ^[1-9][0-9]*$ && "$MAX_SECONDS" =~ ^[1-9][0-9]*$ ]] || exit 1
declare -F petta >/dev/null || { echo "Run export -f petta in WSL before launching this script." >&2; exit 1; }
export -f petta
for policy in "${POLICIES[@]}"; do
    case "$policy" in defaultDynamic|defaultFixed|thresholdDynamic|thresholdFixed|confidenceFirst|queryRelevance) ;; *) exit 1 ;; esac
done
for setting in "${CASES[@]}"; do
    [[ "$setting" =~ ^(distractors|branching):[0-9]+$ ]] || exit 1
done
for order in "${ORDERS[@]}"; do
    case "$order" in original|reversed) ;; *) exit 1 ;; esac
done
[[ ! -e "$RESULTS_DIR/timings.csv" ]] || { echo "Choose a new SCALING_RESULTS_DIR; timings already exist." >&2; exit 1; }
mkdir -p "$RESULTS_DIR"
runFile="$(mktemp "$EVALUATION_DIR/.scaling_runtime.XXXXXX.metta")"
outputFile="$(mktemp "$EVALUATION_DIR/.scaling_output.XXXXXX")"
errorFile="$(mktemp "$EVALUATION_DIR/.scaling_errors.XXXXXX")"
timeFile="$(mktemp "$EVALUATION_DIR/.scaling_time.XXXXXX")"
cleanup() { rm -f -- "$runFile" "$outputFile" "$errorFile" "$timeFile"; }
trap cleanup EXIT
writeEntry() {
    sed '/^!(scalingBenchmarkReport/,$d' "$EVALUATION_DIR/scaling_benchmark.metta" > "$runFile"
    printf '%s\n' "$1" >> "$runFile"
}
runTimed() {
    local kind="$1" family="$2" size="$3" order="$4" policy="$5" repeat="$6"
    local exitCode status timing
    if /usr/bin/time -f '%e,%U,%S,%M' -o "$timeFile" \
        timeout --signal=TERM --kill-after=5s "$MAX_SECONDS" \
        bash -c 'petta "$1"' bash "$runFile" > "$outputFile" 2> "$errorFile"; then
        exitCode=0
    else
        exitCode=$?
    fi
    status=ok
    if [[ "$exitCode" != 0 ]]; then
        status=processError
    elif grep -Eq 'ERROR|❌|scalingError|validationError' "$outputFile" "$errorFile"; then
        status=evaluationError
    elif [[ "$kind" == reasoning ]] && ! grep -q '^(scalingResult ' "$outputFile"; then
        status=missingResult
    elif [[ "$kind" == startup ]] && ! grep -qx '0' "$outputFile"; then
        status=missingResult
    fi
    timing="$(tail -n 1 "$timeFile")"
    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s\n' \
        "$kind" "$family" "$size" "$order" "$policy" "$repeat" "$timing" "$exitCode" "$status" >> "$RESULTS_DIR/timings.csv"
    printf 'RUN|%s|%s|%s|%s|%s|%s\n' "$kind" "$family" "$size" "$order" "$policy" "$repeat" >> "$RESULTS_DIR/outputs.txt"
    cat "$outputFile" >> "$RESULTS_DIR/outputs.txt"
    if [[ -s "$errorFile" ]]; then
        printf 'RUN|%s|%s|%s|%s|%s|%s\n' "$kind" "$family" "$size" "$order" "$policy" "$repeat" >> "$RESULTS_DIR/errors.txt"
        cat "$errorFile" >> "$RESULTS_DIR/errors.txt"
    fi
}
{
    printf 'Recorded UTC: '; date -u +%FT%TZ
    printf 'Git base (working tree may differ): '; git rev-parse HEAD
    printf 'Kernel: '; uname -sr
    swipl --version
    printf 'Logical CPUs: '; getconf _NPROCESSORS_ONLN
    awk '/^MemTotal:/ {print}' /proc/meminfo
    printf 'Repeats: %s\nTimeout seconds: %s\nCases: %s\nPolicies: %s\nOrders: %s\n' \
        "$REPEATS" "$MAX_SECONDS" "${CASES[*]}" "${POLICIES[*]}" "${ORDERS[*]}"
    printf 'PeTTa shell function SHA256: '; declare -f petta | sha256sum
    sha256sum "$EVALUATION_DIR/scaling.metta" "$EVALUATION_DIR/scaling_benchmark.metta" \
        "$EVALUATION_DIR/search_work.metta" "$EVALUATION_DIR/evaluation.metta" \
        "$EVALUATION_DIR/../pln.metta" "$EVALUATION_DIR/../selection.metta"
} > "$RESULTS_DIR/environment.txt"
printf '%s\n' 'kind,family,size,order,policy,repeat,wallSeconds,userSeconds,systemSeconds,peakRssKiB,exitCode,status' > "$RESULTS_DIR/timings.csv"

writeEntry '!(+ 0 0)'
timeout --signal=TERM --kill-after=5s "$MAX_SECONDS" bash -c 'petta "$1"' bash "$runFile" > "$RESULTS_DIR/warmup.out" 2> "$RESULTS_DIR/warmup.err"
for ((repeat=1; repeat<=REPEATS; repeat++)); do
    writeEntry '!(+ 0 0)'
    runTimed startup none 0 none none "$repeat"
    for setting in "${CASES[@]}"; do
        family="${setting%%:*}"
        size="${setting#*:}"
        for order in "${ORDERS[@]}"; do
            for ((offset=0; offset<${#POLICIES[@]}; offset++)); do
                policy="${POLICIES[$(((offset + repeat - 1) % ${#POLICIES[@]}))]}"
                writeEntry "!(scalingBenchmarkRun $policy $family $size $order)"
                runTimed reasoning "$family" "$size" "$order" "$policy" "$repeat"
            done
        done
        printf 'Repeat %s/%s complete: %s\n' "$repeat" "$REPEATS" "$setting"
    done
done
if awk -F, 'NR>1 && $12 != "ok" {bad=1} END {exit !bad}' "$RESULTS_DIR/timings.csv"; then
    echo "Some runs failed; inspect timings.csv and preserved logs." >&2
    exit 1
fi
printf 'Saved timings to %s\n' "$RESULTS_DIR/timings.csv"
