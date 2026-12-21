# Budget harness: score GPT Researcher on 5 English tasks for about $1 to $3

This folder runs [GPT Researcher](https://github.com/assafelovic/gpt-researcher) on a fixed 5-task English slice of DeepResearch Bench. Then `run_budget.sh` scores the reports with a cheap judge and a free citation checker.

**Use it to compare your own versions with each other.** Budget-judge scores are not comparable with the public leaderboard. For a leaderboard-style number, rescore your best run once with `--official-judge`.

## The slice

`data/prompt_data/query_slice_en5.jsonl` holds 5 English tasks on different topics:

| id | Topic | Task (shortened) |
| --- | --- | --- |
| 52 | Finance & Business | Investment philosophies of Duan Yongping, Buffett, and Munger |
| 59 | Science & Technology | How migrating birds navigate |
| 69 | Software Development | Google's A2A protocol vs. MCP (differences and connections) |
| 77 | Health | Need for closure and misinformation acceptance |
| 88 | Art & Design | Netflix's adaptation of *One Hundred Years of Solitude* |

Keep the slice fixed so scores from different runs stay comparable.

## Setup

```bash
pip install -r requirements.txt
pip install crawl4ai && crawl4ai-setup        # free local page reader
pip install gpt-researcher                    # SCRAPER=crawl4ai needs a version with the crawl4ai scraper
```

API keys go in your shell environment or a `.env` file that is never committed:

- `OPENAI_API_KEY` for GPT Researcher, and for the judge with `LLM_BACKEND=openai`
- or `OPENROUTER_API_KEY` for the judge (the default backend)

You don't need Tavily or Jina keys: search uses DuckDuckGo and citation checks use crawl4ai.

## Run it

```bash
# 1. See the plan and settings. This is free and makes no API calls.
python -m harness.run_gptr --name gptr-budget-v1 --dry-run

# 2. Write the 5 reports. Stops starting new tasks after $5 (--max_cost_usd to change).
python -m harness.run_gptr --name gptr-budget-v1

# 3. Score them with the budget judge (RACE + FACT).
LLM_BACKEND=openai ./run_budget.sh gptr-budget-v1

# 4. Optional, about $2: rescore the best run with the official judge.
LLM_BACKEND=openai ./run_budget.sh gptr-budget-v1 --official-judge
```

Results go to `results-budget/` (or `results-official/`). Agent cost per task goes to `data/test_data/raw_data/<name>.costs.jsonl`.

## Default settings

| Step | Budget default | Change with |
| --- | --- | --- |
| Agent models | `openai:gpt-5.4-mini` for fast, smart, and strategic | `FAST_LLM`, `SMART_LLM`, `STRATEGIC_LLM` |
| Search | DuckDuckGo (free) | `RETRIEVER` |
| Page reading | crawl4ai (free, local) | `SCRAPER` |
| RACE judge | `gpt-5.4-mini` (official: `gpt-5.5`) | `RACE_MODEL` |
| Article cleaning | `gpt-5.4-nano` (official: `gpt-5.6-luna`) | `CLEAN_MODEL` |
| FACT checks | `gpt-5.4-mini` | `FACT_MODEL` |
| Citation page fetches | crawl4ai (free) | `CITATION_SCRAPER=jina` |

Change one setting per run and give each run a new `--name`.

## Rough cost per run (estimates, not measured yet)

| Part | Cost |
| --- | --- |
| 5 deep reports on GPT-5.4 mini | about $1 to $2 |
| Budget judge, RACE + FACT | about $0.25 |
| Search and page reading | $0 |
| Optional official-judge rescore | about $2 |

## Caveats

- **5 tasks is a small sample.** Treat RACE gaps under about 0.03 as a tie.
- **DuckDuckGo rate-limits** and finds fewer sources than paid search, which may lower FACT scores.
- **crawl4ai opens a browser per page**, so it is slower than plain HTTP. Lower `N_TOTAL_PROCESS` if your machine struggles.
