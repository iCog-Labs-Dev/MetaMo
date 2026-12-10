#!/usr/bin/env bash
set -euo pipefail

EVALUATION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
METAMO_DIR="$(cd "$EVALUATION_DIR/../../.." && pwd)"
RESULTS_DIR="${BOUNDED_RESULTS_DIR:-$EVALUATION_DIR/results/bounded_runtime}"
REPEATS="${BOUNDED_REPEATS:-3}"
MAX_SECONDS="${BOUNDED_MAX_SECONDS:-60}"
[[ "$REPEATS" =~ ^[1-9][0-9]*$ && "$MAX_SECONDS" =~ ^[1-9][0-9]*$ ]] || exit 1
cd "$METAMO_DIR"
RESULTS_DIR="$(realpath -m "$RESULTS_DIR")"
case "$RESULTS_DIR" in "$METAMO_DIR"/*) ;; *) echo "Results must stay inside MetaMo." >&2; exit 1 ;; esac
declare -F petta >/dev/null || { echo "Export the WSL petta function before running this script." >&2; exit 1; }
export -f petta
[[ ! -e "$RESULTS_DIR/timings.csv" ]] || { echo "Choose a new BOUNDED_RESULTS_DIR; timings already exist." >&2; exit 1; }
mkdir -p "$RESULTS_DIR"
runFile="$(mktemp "$EVALUATION_DIR/.bounded_runtime.XXXXXX.metta")"
outputFile="$(mktemp "$EVALUATION_DIR/.bounded_output.XXXXXX")"
errorFile="$(mktemp "$EVALUATION_DIR/.bounded_errors.XXXXXX")"
timeFile="$(mktemp "$EVALUATION_DIR/.bounded_time.XXXXXX")"
cleanup() { rm -f -- "$runFile" "$outputFile" "$errorFile" "$timeFile"; }
trap cleanup EXIT
writeEntry() {
    sed '/^!(boundedSearchGrid)/,$d' "$EVALUATION_DIR/bounded_search_benchmark.metta" > "$runFile"
    printf '%s\n' "$1" >> "$runFile"
}
runTimed() {
    local mode="$1" family="$2" size="$3" order="$4" repeat="$5" exitCode=0 status=ok
    /usr/bin/time -f '%e,%U,%S,%M' -o "$timeFile" \
        timeout --signal=TERM --kill-after=5s "$MAX_SECONDS" \
        bash -c 'petta "$1"' bash "$runFile" > "$outputFile" 2> "$errorFile" || exitCode=$?
    if [[ "$exitCode" != 0 ]]; then status=processError
    elif grep -Eq 'ERROR|validationError|scalingError|partial ' "$outputFile" "$errorFile"; then status=evaluationError
    elif [[ "$mode" != startup ]] && ! grep -q '^(scalingResult ' "$outputFile"; then status=missingResult
    elif [[ "$mode" == startup ]] && ! grep -qx '0' "$outputFile"; then status=missingResult
    fi
    printf '%s,%s,%s,%s,%s,%s,%s,%s\n' "$mode" "$family" "$size" "$order" "$repeat" \
        "$(tail -n 1 "$timeFile")" "$exitCode" "$status" >> "$RESULTS_DIR/timings.csv"
    printf 'RUN|%s|%s|%s|%s|%s\n' "$mode" "$family" "$size" "$order" "$repeat" >> "$RESULTS_DIR/outputs.txt"
    cat "$outputFile" >> "$RESULTS_DIR/outputs.txt"
    cat "$errorFile" >> "$RESULTS_DIR/errors.txt"
}
{
    date -u +%FT%TZ
    git rev-parse HEAD
    uname -sr
    swipl --version
    printf 'Repeats: %s\nTimeout: %s\nApplication budget: 3\nConfidence: 0.7\n' "$REPEATS" "$MAX_SECONDS"
    printf 'Bounded: 512 total pair checks, 16 candidates per step, query-first ordering\n'
    declare -f petta | sha256sum
    sha256sum "$EVALUATION_DIR/../proposal_search.metta" "$EVALUATION_DIR/../bounded_reasoning.metta" \
        "$EVALUATION_DIR/bounded_search.metta" "$EVALUATION_DIR/bounded_search_benchmark.metta"
} > "$RESULTS_DIR/environment.txt"
printf 'mode,family,size,order,repeat,wallSeconds,userSeconds,systemSeconds,peakRssKiB,exitCode,status\n' > "$RESULTS_DIR/timings.csv"
writeEntry '!(+ 0 0)'
timeout "$MAX_SECONDS" bash -c 'petta "$1"' bash "$runFile" > "$RESULTS_DIR/warmup.txt" 2>&1
for ((repeat=1; repeat<=REPEATS; repeat++)); do
    writeEntry '!(+ 0 0)'
    runTimed startup none 0 none "$repeat"
    for setting in distractors:128 branching:16; do
        family="${setting%%:*}"; size="${setting#*:}"
        for order in original reversed; do
            modes=(exhaustive bounded)
            if ((repeat % 2 == 0)); then modes=(bounded exhaustive); fi
            for mode in "${modes[@]}"; do
                writeEntry "!(scalingResultFrom (boundedSearchEvaluate $mode (inferenceQualityRequest $order (scalingRequest $family $size)) 3 0.7))"
                runTimed "$mode" "$family" "$size" "$order" "$repeat"
            done
        done
        printf 'Repeat %s/%s: %s complete\n' "$repeat" "$REPEATS" "$setting"
    done
done
if awk -F, 'NR>1 && $11 != "ok" {bad=1} END {exit !bad}' "$RESULTS_DIR/timings.csv"; then
    echo "Some runs failed; inspect the saved logs." >&2
    exit 1
fi
printf 'Saved timings to %s\n' "$RESULTS_DIR/timings.csv"
