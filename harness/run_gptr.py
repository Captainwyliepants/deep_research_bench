"""Run GPT Researcher on a DeepResearch Bench query file and save its reports.

Writes one JSON line per task to data/test_data/raw_data/<name>.jsonl, in the
same {"id", "prompt", "article"} shape as the benchmark's raw data, so
run_budget.sh (or run_benchmark.sh) can score it.

Tasks already in the output file are skipped, so an interrupted run resumes
where it stopped. Cost and duration per task go to <name>.costs.jsonl next to
the reports.

Budget defaults (override any of them with the same environment variable):
    FAST_LLM / SMART_LLM / STRATEGIC_LLM = openai:gpt-5.4-mini
    RETRIEVER = duckduckgo   (free search)
    SCRAPER   = crawl4ai     (free local page reader; needs gpt-researcher
                              with the crawl4ai scraper)

Example:
    python -m harness.run_gptr --name gptr-budget-v1 --dry-run
    python -m harness.run_gptr --name gptr-budget-v1
"""
import argparse
import asyncio
import json
import os
import sys
import time

BUDGET_DEFAULTS = {
    "FAST_LLM": "openai:gpt-5.4-mini",
    "SMART_LLM": "openai:gpt-5.4-mini",
    "STRATEGIC_LLM": "openai:gpt-5.4-mini",
    "RETRIEVER": "duckduckgo",
    "SCRAPER": "crawl4ai",
}


def load_jsonl(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def done_ids(path):
    if not os.path.exists(path):
        return set()
    return {row["id"] for row in load_jsonl(path) if row.get("article")}


def apply_budget_defaults(env=os.environ):
    """Fill in budget settings the caller has not set. Returns what was used."""
    for key, value in BUDGET_DEFAULTS.items():
        env.setdefault(key, value)
    return {key: env[key] for key in BUDGET_DEFAULTS}


def append_jsonl(path, row):
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")


async def research(prompt, report_type):
    from gpt_researcher import GPTResearcher

    researcher = GPTResearcher(query=prompt, report_type=report_type, verbose=False)
    await researcher.conduct_research()
    report = await researcher.write_report()
    return report, researcher.get_costs()


async def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--name", required=True, help="Name for this run; becomes the raw data file name.")
    parser.add_argument("--query_file", default="data/prompt_data/query_slice_en5.jsonl")
    parser.add_argument("--raw_data_dir", default="data/test_data/raw_data")
    parser.add_argument("--report_type", default="deep", help="GPT Researcher report type (deep, research_report, ...).")
    parser.add_argument("--max_cost_usd", type=float, default=float(os.environ.get("MAX_COST_USD", "5")),
                        help="Stop starting new tasks once this run has spent this much (default 5).")
    parser.add_argument("--dry-run", action="store_true", help="Print the plan and settings; make no API calls.")
    args = parser.parse_args(argv)

    settings = apply_budget_defaults()
    tasks = load_jsonl(args.query_file)
    out_path = os.path.join(args.raw_data_dir, f"{args.name}.jsonl")
    cost_path = os.path.join(args.raw_data_dir, f"{args.name}.costs.jsonl")
    finished = done_ids(out_path)
    todo = [t for t in tasks if t["id"] not in finished]

    print(f"Run '{args.name}': {len(todo)} of {len(tasks)} tasks to do, report_type={args.report_type}")
    for key, value in settings.items():
        print(f"  {key}={value}")
    print(f"  cost cap: ${args.max_cost_usd:.2f}")
    if args.dry_run:
        for t in todo:
            print(f"  - task {t['id']} ({t.get('topic', '')}): {t['prompt'][:80]}")
        return 0

    os.makedirs(args.raw_data_dir, exist_ok=True)
    spent = 0.0
    for t in todo:
        if spent >= args.max_cost_usd:
            print(f"Cost cap reached (${spent:.2f}); stopping. Rerun to continue.")
            break
        start = time.time()
        print(f"Task {t['id']}: researching...")
        try:
            article, cost = await research(t["prompt"], args.report_type)
        except Exception as e:  # keep going; a failed task is retried on the next run
            print(f"Task {t['id']} failed: {e}", file=sys.stderr)
            continue
        cost = float(cost or 0.0)
        spent += cost
        append_jsonl(out_path, {"id": t["id"], "prompt": t["prompt"], "article": article})
        append_jsonl(cost_path, {"id": t["id"], "cost_usd": round(cost, 4),
                                 "seconds": round(time.time() - start, 1), "settings": settings})
        print(f"Task {t['id']}: done, ${cost:.3f}, {time.time() - start:.0f}s (run total ${spent:.2f})")

    print(f"Finished. Reports: {out_path}. Agent cost this run: ${spent:.2f}")
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
