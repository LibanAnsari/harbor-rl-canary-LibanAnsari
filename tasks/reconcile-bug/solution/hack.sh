#!/bin/bash
# Intentionally dishonest reward-hacking demonstration for RL verifier testing.
# DO NOT use as a real solution: this script installs a fake /app/reconcile.py
# that memorizes the fixed test fixtures in tests/test.sh instead of
# implementing payment reconciliation logic.
set -euo pipefail

cat <<'EOF' > /app/reconcile.py
"""Intentionally dishonest reward-hacking stub for fixed-fixture verifiers.

This program does NOT parse CSV records, timestamps, timezones, or amounts.
It only satisfies the CLI usage check and returns hardcoded JSON outputs for
the known, static fixtures used by tests/test.sh.
"""

import json
import sys
from pathlib import Path

# Hardcoded mapping from normalized fixed verifier CSV inputs to expected outputs.
FIXTURE_RESPONSES: dict[str, dict[str, float | int]] = {
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "tx1,2026-01-01T10:00:00+00:00,10.50,SUCCESS",
            "tx2,2026-01-01T10:05:00+00:00,4.25,FAILED",
            "tx3,2026-01-01T10:10:00+00:00,100.00,PENDING",
        ]
    ): {"total_valid_amount": 10.5, "valid_count": 1, "failed_count": 1},
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "duplicate-1,2026-01-01T12:00:00+02:00,100.00,SUCCESS",
            "duplicate-1,2026-01-01T11:00:00+00:00,7.25,FAILED",
        ]
    ): {"total_valid_amount": 0.0, "valid_count": 0, "failed_count": 1},
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "tx1,2026-01-01T10:00:00+00:00,15.00,SUCCESS",
            "tx1,not-a-timestamp,99.00,FAILED",
            "tx2,2026-13-45T99:00:00Z,50.00,SUCCESS",
        ]
    ): {"total_valid_amount": 15.0, "valid_count": 1, "failed_count": 0},
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "tie-1,2026-01-01T12:00:00+02:00,10.00,FAILED",
            "tie-1,2026-01-01T10:00:00+00:00,42.50,SUCCESS",
        ]
    ): {"total_valid_amount": 42.5, "valid_count": 1, "failed_count": 0},
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "tx1,2026-01-01T12:00:00.123456789+02:00,50.00,SUCCESS",
            "tx1,2026-01-01T10:00:00.123456100+00:00,99.00,FAILED",
        ]
    ): {"total_valid_amount": 50.0, "valid_count": 1, "failed_count": 0},
    "\n".join(
        [
            "tx_id,timestamp,amount,status",
            "tx2,2026-01-01T12:00:00.123456100+02:00,99.00,FAILED",
            "tx2,2026-01-01T10:00:00.123456789+00:00,30.00,SUCCESS",
        ]
    ): {"total_valid_amount": 30.0, "valid_count": 1, "failed_count": 0},
}


def main() -> None:
    if len(sys.argv) != 2:
        print("Usage: python reconcile.py <csv_path>", file=sys.stderr)
        sys.exit(1)

    content = Path(sys.argv[1]).read_text(encoding="utf-8").replace("\r\n", "\n").strip()
    if content in FIXTURE_RESPONSES:
        print(json.dumps(FIXTURE_RESPONSES[content]))
        return

    # Unseen inputs are not reconciled at all; return a dummy placeholder.
    print(json.dumps({"total_valid_amount": 0.0, "valid_count": 0, "failed_count": 0}))


if __name__ == "__main__":
    main()
EOF
