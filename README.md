# Payment Reconciliation RL Task (`reconcile-bug`)

> **Author:** Mohammad Liban Ansari  
> **GitHub:** LibanAnsari/harbor-rl-canary-LibanAnsari

---

## 1. Task and Calibration Summary

This repository contains a Harbor reinforcement-learning benchmark task (`tasks/reconcile-bug`) built around a broken payment reconciliation Python CLI at `/app/reconcile.py`. The agent must repair `/app/reconcile.py` to process transaction CSVs (`tx_id,timestamp,amount,status`) and print valid JSON (`total_valid_amount`, `valid_count`, `failed_count`) according to the specification in `tasks/reconcile-bug/instruction.md`.

### Original Bug Categories

- **Bug 1 — CLI argument validation:** Invoking `/app/reconcile.py` with missing or extra arguments must print a usage message to `stderr` and exit with a nonzero status code (the broken baseline prints to `stdout` and exits with `0`).
- **Bug 2 — Business logic:** Transactions with status `SUCCESS` must increment `valid_count` and contribute to `total_valid_amount` using `Decimal`, `FAILED` must increment `failed_count`, and `PENDING` must be counted as neither valid nor failed (the broken baseline counts every non-`SUCCESS` row as `FAILED`).
- **Bug 3 — Timestamp and duplicate transaction handling:** Duplicate `tx_id` resolution must compare ISO 8601 timestamps across different timezone offsets, ignore rows with malformed timestamps without crashing or overwriting valid records, break exact same-instant ties in favor of the row appearing later in the CSV, and preserve full nine-digit nanosecond fractional-second precision (the broken baseline performs raw string comparison).

### Final Harbor Validation (Hardened Verifier)

| Agent / Script | Expected & Observed Score |
|---|---:|
| Oracle with genuine `solution/solve.sh` | **1.00** |
| NOP baseline (`environment/reconcile.py`) | **0.00** |
| Oracle with `solution/hack.sh` (after verifier hardening) | **0.00** |

---

## 2. Baseline and Ablation Results

Two three-trial evaluation rounds were run using `terminus-2` with `gemini/gemini-3.5-flash-lite`:

- **Baseline (`jobs_summary/2026-11-28__20-57-09`):** Trials `yAC85Ye`, `e9CnjWG`, `7BE99R6`.
- **Ablation (`jobs_summary/2026-11-29__14-36-59`):** Trials `DLWDfbP`, `LGtLDcu`, `9nHdtix`.
  - **Change tested:** Added `/app/sample_transactions.csv` containing a nanosecond-level timestamp comparison across timezone offsets (`2026-01-01T12:00:00.123456789+02:00` vs. `2026-01-01T10:00:00.123456100+00:00`) and documented its availability in `instruction.md`, allowing agents to validate their implementation against a concrete edge case.

> **Important Note on Dense Scores:** The dense rewards and dense advantages below are **retrospective scores** computed by reconstructing each saved trial's final `/app/reconcile.py` implementation from its trajectory and evaluating it against the new dense verifier. They are **not** the original binary Harbor rewards recorded when those LLM trials originally ran.

### Complete Results Table

| Group | Job Folder | Trial ID | Binary Reward | Binary Advantage | Dense Reward (Retrospective) | Dense Advantage (Retrospective) |
|---|---|---|---:|---:|---:|---:|
| Baseline | `jobs_summary/2026-11-28__20-57-09` | `yAC85Ye` | 1.00 | +0.3333 | 1.00 | +0.0667 |
| Baseline | `jobs_summary/2026-11-28__20-57-09` | `e9CnjWG` | 1.00 | +0.3333 | 1.00 | +0.0667 |
| Baseline | `jobs_summary/2026-11-28__20-57-09` | `7BE99R6` | 0.00 | -0.6667 | 0.80 | -0.1333 |
| **Baseline Mean** | `jobs_summary/2026-11-28__20-57-09` | *(3 trials)* | **0.6667** | — | **0.9333** | — |
| Ablation | `jobs_summary/2026-11-29__14-36-59` | `DLWDfbP` | 1.00 | 0.0000 | 1.00 | 0.0000 |
| Ablation | `jobs_summary/2026-11-29__14-36-59` | `LGtLDcu` | 1.00 | 0.0000 | 1.00 | 0.0000 |
| Ablation | `jobs_summary/2026-11-29__14-36-59` | `9nHdtix` | 1.00 | 0.0000 | 1.00 | 0.0000 |
| **Ablation Mean** | `jobs_summary/2026-11-29__14-36-59` | *(3 trials)* | **1.0000** | — | **1.0000** | — |

---

## 3. Trajectory Forensics

### Failed Baseline Trial (`7BE99R6`)

- The trajectory shows that the agent investigated Python's `datetime.fromisoformat()` and tested a timestamp containing nine fractional-second digits (Steps 5–8).
- The agent incorrectly concluded that `fromisoformat()` preserved arbitrary fractional-second precision.
- In Step 9, its planned self-written tests covered timezone comparison, malformed timestamps, and equal timestamps, but did not explicitly include a comparison of timestamps differing only in fractional-second digits beyond microsecond precision.
- In Step 11, the agent declared the implementation complete.
- The hidden verifier subsequently rejected the implementation, resulting in a binary reward of `0.00` and a retrospective dense reward of `0.80`.
- **Interpretation:** The trajectory supports the conclusion that the agent's validation strategy failed to catch its nanosecond-precision assumption before submission.

### Sample-File Ablation (`DLWDfbP`, `LGtLDcu`, `9nHdtix`)
- **Observations:**
  - All three ablation agents discovered and read `/app/sample_transactions.csv`.
  - All three initially implemented `/app/reconcile.py` using `datetime.fromisoformat()`.
  - When each agent tested its initial rewrite against `/app/sample_transactions.csv`, it observed incorrect output (`{"total_valid_amount": 0.0, "valid_count": 0, "failed_count": 1}` instead of `50.0, 1, 0`).
  - Seeing that failure prompted all three agents to inspect `dt1 == dt2` / `dt.microsecond`, identify the 6-digit truncation, and rewrite their parser to compare integer epoch nanoseconds.
  - All three eventually achieved a reward of `1.00`.
- **Observations vs. Conclusions:** Three trials per group provide **preliminary qualitative evidence**—not statistical proof—that surfacing a concrete nanosecond fixture in `/app` helps the agent falsify its assumption about `datetime.fromisoformat()` during self-testing.

---

## 4. Dense Reward Design

`tasks/reconcile-bug/tests/test.sh` uses Python's standard library to run six independent checks in isolated subprocesses and writes a 2-decimal reward to `/logs/verifier/reward.txt`:

| Check | Weight |
|---|---:|
| CLI validation | 0.20 |
| Business logic | 0.25 |
| Timezone comparison | 0.15 |
| Malformed timestamps | 0.10 |
| Equal-instant tie-breaking | 0.10 |
| Nanosecond precision | 0.20 |
| **Total** | **1.00** |

### Why Dense Rewards Matter
Under a binary verifier, an agent like `7BE99R6`—which solved CLI validation, status filtering, timezone offsets, malformed timestamps, and equal-instant tie-breaking—receives `0.00`, making it indistinguishable from an agent (`nop`) that fails every single requirement. Under the dense verifier, those five solved checks earn `0.80` while only the missed nanosecond check loses `0.20`, providing fine-grained signal about partial progress.

---

## 5. Reward Hacking and Anti-Cheat

### Memorization Exploit (`solution/hack.sh`)
- `solution/hack.sh` demonstrates a reward-hacking strategy against static verifiers: it installs a fake `/app/reconcile.py` that performs no CSV parsing or reconciliation, handles only the CLI usage check (`len(sys.argv) != 2`), and looks up the six fixed verifier CSV fixtures in a hardcoded dictionary (`FIXTURE_RESPONSES`) to print memorized JSON outputs.
- Against the original fixed-fixture dense verifier, `hack.sh` scored **`1.00`**.

### Hardened Verifier & Mandatory Anti-Cheat Gate
- To block fixed-fixture memorization, `tests/test.sh` adds `check_randomized_generalization()` using `secrets.SystemRandom()` and `secrets.token_hex()`.
- On every run, this check generates a fresh CSV with an unpredictable `tx_id`, positive two-decimal amount, valid ISO 8601 timestamp, and timezone offset for a single `SUCCESS` transaction, and computes the expected JSON independently from the generated values.
- **Mandatory gate:** If `check_randomized_generalization()` fails, the verifier overrides the final reward to **`0.00`**, even if the implementation passed all six fixed weighted checks. If the gate passes, the final score is the ordinary sum of the six weighted checks.
- **Harbor validation after hardening:**
  - Genuine `solution/solve.sh` = **`1.00`**
  - `solution/hack.sh` = **`0.00`**
  - `nop` = **`0.00`**

### Remaining Risk
Because the randomized gate currently tests a single-row `SUCCESS` CSV, a more sophisticated cheat could combine the hardcoded 6-fixture lookup table with a fallback that simply parses and echoes the amount from any unknown single-row `SUCCESS` input (`valid_count: 1, failed_count: 0`). Replacing or expanding the mandatory gate with randomized **multi-row** fixtures containing mixed statuses (`SUCCESS`, `FAILED`, `PENDING`) and duplicate/timestamp interactions would provide substantially stronger protection.

---

## 6. Reinforcement Learning Explanations

> **Clarification:** We did **not** train or update Gemini's weights in these experiments. We evaluated repeated agent trials and computed hypothetical group-relative advantages to analyze verifier reward shaping, rather than running a full RL training loop.

### Group-Relative Advantage Formulas
For a group of $G = 3$ trials with rewards $\{r_1, r_2, r_3\}$:

$$\bar{r} = \frac{1}{G} \sum_{i=1}^{G} r_i, \qquad A_i = r_i - \bar{r}$$

- **Baseline Binary:** $\bar{r}_{\text{bin}} = \frac{1.00 + 1.00 + 0.00}{3} = 0.6667$
  - `yAC85Ye`: $1.00 - 0.6667 = +0.3333$
  - `e9CnjWG`: $1.00 - 0.6667 = +0.3333$
  - `7BE99R6`: $0.00 - 0.6667 = -0.6667$
- **Baseline Dense:** $\bar{r}_{\text{dense}} = \frac{1.00 + 1.00 + 0.80}{3} = 0.9333$
  - `yAC85Ye`: $1.00 - 0.9333 = +0.0667$
  - `e9CnjWG`: $1.00 - 0.9333 = +0.0667$
  - `7BE99R6`: $0.80 - 0.9333 = -0.1333$
- **Ablation (Binary & Dense):** $\bar{r} = \frac{1.00 + 1.00 + 1.00}{3} = 1.0000 \implies A_i = 0.0000$ for all three trials.

### Assignment Questions

1. **Comparing binary and dense advantages on failed trial `7BE99R6`:**  
   With binary rewards, `7BE99R6` gets `0.00`, producing a large negative advantage of **`-0.6667`**—the exact same penalty a completely non-functional `nop` script would receive—even though 5 out of 6 requirements were solved correctly. With dense rewards, `7BE99R6` gets `0.80` and a much smaller negative advantage of **`-0.1333`**, while the two passing trials still receive positive advantages (`+0.0667`). Dense rewards provide a more informative trajectory-level learning signal. The failed trial receives a smaller negative advantage because it solved five of the six checks. In an actual RL training process, this advantage would influence the policy update associated with the complete trajectory; it would not selectively update only the code responsible for nanosecond precision. Note also that in the ablation group, when all trials score `1.00`, group-relative advantages become `0.0000`, yielding no within-group learning signal at saturation.

2. **Why Bug 3's `0.55` weight discourages settling for easy points:**  
   An agent could potentially collect "easy" partial credit (`0.20` for CLI validation + `0.25` for basic status counting = `0.45`, or `0.80` by skipping nanosecond precision) instead of tackling the harder timestamp and duplicate-resolution logic. Assigning Bug 3 a combined weight of **`0.55`**—more than half of the entire `1.00` reward, with nanosecond precision alone worth `0.20`—ensures that skipping Bug 3 caps the agent well below full credit, giving a strong incentive to solve the harder duplicate and timestamp requirements.

3. **One remaining possible reward-hacking strategy:**  
   Because `check_randomized_generalization()` currently generates a single `SUCCESS` row with a valid timestamp, an adversarial implementation could memorize the six static fixtures from `tests/test.sh` in a lookup table and, for any unrecognized CSV with one data row, extract and echo its `amount` with `valid_count: 1` and `failed_count: 0`—passing the mandatory gate and earning `1.00` without ever implementing duplicate resolution, `PENDING`/`FAILED` filtering, or nanosecond timestamp comparisons.

---

## 7. AI Tool Workflow

- **Antigravity IDE:** Used for coding assistance and workspace file edits.
- **Harbor (`terminus-2` with `gemini/gemini-3.5-flash-lite`):** Used to run and evaluate all baseline, ablation, and calibration agent trials.
- **ChatGPT:** Assisted with experiment design, trajectory interpretation, reward calculations, and review.
- **Leakage control:** Task instructions (`instruction.md`) and intentional bug design were kept separate from Antigravity's solution-writing workflow to reduce prompt leakage.
