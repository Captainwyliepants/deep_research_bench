#!/bin/bash
# Budget scoring for a 5-task English slice: cheap judge, free citation scraper.
#
# Usage:  ./run_budget.sh <run-name> [--race-only] [--official-judge]
#
#   <run-name>        Reports must be in data/test_data/raw_data/<run-name>.jsonl
#                     (harness/run_gptr.py writes them there).
#   --race-only       Skip FACT (citation checking).
#   --official-judge  Score RACE with the leaderboard judge (gpt-5.5) instead of
#                     gpt-5.4-mini. Results go to results-official/ so the two
#                     judges' scores never mix.
#
# Scores from the budget judge are only comparable with other budget-judge
# runs, not with the public leaderboard. Keep the judge fixed between runs.
#
# Needs LLM_BACKEND=openai + OPENAI_API_KEY, or OPENROUTER_API_KEY (default
# backend). Any model variable already set in the environment wins.
set -euo pipefail

TARGET_MODEL="${1:?Usage: ./run_budget.sh <run-name> [--race-only] [--official-judge]}"
shift
RACE_ONLY=""
OFFICIAL=""
for arg in "$@"; do
  case "$arg" in
    --race-only) RACE_ONLY=1 ;;
    --official-judge) OFFICIAL=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

QUERY_DATA_PATH="${QUERY_DATA_PATH:-data/prompt_data/query_slice_en5.jsonl}"
RAW_DATA_DIR="data/test_data/raw_data"
RAW_DATA_PATH="$RAW_DATA_DIR/$TARGET_MODEL.jsonl"
N_TOTAL_PROCESS="${N_TOTAL_PROCESS:-3}"

if [[ ! -f "$RAW_DATA_PATH" ]]; then
  echo "No reports at $RAW_DATA_PATH. Run: python -m harness.run_gptr --name $TARGET_MODEL" >&2
  exit 1
fi

# OpenRouter model ids carry an "openai/" prefix; OpenAI ids do not.
if [[ "${LLM_BACKEND:-openrouter}" == "openrouter" ]]; then P="openai/"; else P=""; fi

if [[ -n "$OFFICIAL" ]]; then
  export RACE_MODEL="${RACE_MODEL:-${P}gpt-5.5}"
  export CLEAN_MODEL="${CLEAN_MODEL:-${P}gpt-5.6-luna}"
  OUTPUT_DIR="results-official"
else
  export RACE_MODEL="${RACE_MODEL:-${P}gpt-5.4-mini}"
  OUTPUT_DIR="results-budget"
fi
export CLEAN_MODEL="${CLEAN_MODEL:-${P}gpt-5.4-nano}"
export FACT_MODEL="${FACT_MODEL:-${P}gpt-5.4-mini}"
export CITATION_SCRAPER="${CITATION_SCRAPER:-crawl4ai}"

echo "Scoring '$TARGET_MODEL' on $QUERY_DATA_PATH"
echo "  RACE judge: $RACE_MODEL | cleaning: $CLEAN_MODEL | FACT: $FACT_MODEL | citation scraper: $CITATION_SCRAPER"
echo "  results: $OUTPUT_DIR/"

RACE_OUTPUT="$OUTPUT_DIR/race/$TARGET_MODEL"
CLEANED_DIR="$OUTPUT_DIR/cleaned_data"
mkdir -p "$RACE_OUTPUT" "$CLEANED_DIR"
python -u deepresearch_bench_race.py "$TARGET_MODEL" --raw_data_dir "$RAW_DATA_DIR" --cleaned_data_dir "$CLEANED_DIR" \
  --max_workers "$N_TOTAL_PROCESS" --query_file "$QUERY_DATA_PATH" --output_dir "$RACE_OUTPUT" --only_en

if [[ -n "$RACE_ONLY" || -n "$OFFICIAL" ]]; then
  echo "Done. RACE result: $RACE_OUTPUT/race_result.txt"
  exit 0
fi

CITATION_OUTPUT="$OUTPUT_DIR/fact/$TARGET_MODEL"
mkdir -p "$CITATION_OUTPUT"
python -u -m utils.extract --raw_data_path "$RAW_DATA_PATH" --output_path "$CITATION_OUTPUT/extracted.jsonl" \
  --query_data_path "$QUERY_DATA_PATH" --n_total_process "$N_TOTAL_PROCESS"
python -u -m utils.deduplicate --raw_data_path "$CITATION_OUTPUT/extracted.jsonl" --output_path "$CITATION_OUTPUT/deduplicated.jsonl" \
  --query_data_path "$QUERY_DATA_PATH" --n_total_process "$N_TOTAL_PROCESS"
python -u -m utils.scrape --raw_data_path "$CITATION_OUTPUT/deduplicated.jsonl" --output_path "$CITATION_OUTPUT/scraped.jsonl" \
  --n_total_process "$N_TOTAL_PROCESS"
python -u -m utils.validate --raw_data_path "$CITATION_OUTPUT/scraped.jsonl" --output_path "$CITATION_OUTPUT/validated.jsonl" \
  --query_data_path "$QUERY_DATA_PATH" --n_total_process "$N_TOTAL_PROCESS"
python -u -m utils.stat --input_path "$CITATION_OUTPUT/validated.jsonl" --output_path "$CITATION_OUTPUT/fact_result.txt"

echo "Done. RACE: $RACE_OUTPUT/race_result.txt | FACT: $CITATION_OUTPUT/fact_result.txt"
