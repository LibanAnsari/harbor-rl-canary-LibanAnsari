#!/bin/bash
set -u

mkdir -p /logs/verifier

python3 - <<'PY'
import csv
import json
import math
import secrets
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path

APP = Path("/app/reconcile.py")
REWARD_PATH = Path("/logs/verifier/reward.txt")
TIMEOUT_SEC = 10
RNG = secrets.SystemRandom()


def run_reconcile(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(APP), *args],
        capture_output=True,
        text=True,
        timeout=TIMEOUT_SEC,
    )


def write_csv(directory: Path, name: str, rows: list[dict[str, str]]) -> Path:
    csv_path = directory / name
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=["tx_id", "timestamp", "amount", "status"],
        )
        writer.writeheader()
        writer.writerows(rows)
    return csv_path


def assert_reconcile_output(
    csv_path: Path,
    expected_total: float,
    expected_valid: int,
    expected_failed: int,
) -> None:
    res = run_reconcile(str(csv_path))
    if res.returncode != 0:
        raise AssertionError(
            f"expected exit code 0, got {res.returncode}; stderr={res.stderr.strip()!r}"
        )
    output = json.loads(res.stdout)
    expected_keys = {"total_valid_amount", "valid_count", "failed_count"}
    if set(output) != expected_keys:
        raise AssertionError(f"unexpected JSON keys: {set(output)} != {expected_keys}")
    if not isinstance(output["total_valid_amount"], (int, float)) or isinstance(
        output["total_valid_amount"], bool
    ):
        raise AssertionError(f"invalid total_valid_amount type: {output['total_valid_amount']!r}")
    if not math.isclose(
        float(output["total_valid_amount"]), expected_total, rel_tol=1e-6, abs_tol=1e-9
    ):
        raise AssertionError(
            f"total_valid_amount {output['total_valid_amount']!r} != {expected_total!r}"
        )
    if output["valid_count"] != expected_valid:
        raise AssertionError(
            f"valid_count {output['valid_count']!r} != {expected_valid!r}"
        )
    if output["failed_count"] != expected_failed:
        raise AssertionError(
            f"failed_count {output['failed_count']!r} != {expected_failed!r}"
        )


def check_cli_validation() -> None:
    missing = run_reconcile()
    extra = run_reconcile("input.csv", "extra.csv")
    for label, res in (("no-args", missing), ("extra-args", extra)):
        if res.returncode == 0:
            raise AssertionError(f"{label}: expected nonzero exit code, got 0")
        if res.stdout != "":
            raise AssertionError(f"{label}: expected empty stdout, got {res.stdout!r}")
        if res.stderr.strip() == "":
            raise AssertionError(f"{label}: expected usage message on stderr")


def check_business_logic() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        csv_path = write_csv(
            Path(tmp),
            "business_logic.csv",
            [
                {
                    "tx_id": "tx1",
                    "timestamp": "2026-01-01T10:00:00+00:00",
                    "amount": "10.50",
                    "status": "SUCCESS",
                },
                {
                    "tx_id": "tx2",
                    "timestamp": "2026-01-01T10:05:00+00:00",
                    "amount": "4.25",
                    "status": "FAILED",
                },
                {
                    "tx_id": "tx3",
                    "timestamp": "2026-01-01T10:10:00+00:00",
                    "amount": "100.00",
                    "status": "PENDING",
                },
            ],
        )
        assert_reconcile_output(csv_path, 10.50, 1, 1)


def check_timezone_aware_duplicates() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        csv_path = write_csv(
            Path(tmp),
            "timezone_duplicates.csv",
            [
                {
                    "tx_id": "duplicate-1",
                    "timestamp": "2026-01-01T12:00:00+02:00",
                    "amount": "100.00",
                    "status": "SUCCESS",
                },
                {
                    "tx_id": "duplicate-1",
                    "timestamp": "2026-01-01T11:00:00+00:00",
                    "amount": "7.25",
                    "status": "FAILED",
                },
            ],
        )
        assert_reconcile_output(csv_path, 0.00, 0, 1)


def check_malformed_timestamps_ignored() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        csv_path = write_csv(
            Path(tmp),
            "malformed_timestamps.csv",
            [
                {
                    "tx_id": "tx1",
                    "timestamp": "2026-01-01T10:00:00+00:00",
                    "amount": "15.00",
                    "status": "SUCCESS",
                },
                {
                    "tx_id": "tx1",
                    "timestamp": "not-a-timestamp",
                    "amount": "99.00",
                    "status": "FAILED",
                },
                {
                    "tx_id": "tx2",
                    "timestamp": "2026-13-45T99:00:00Z",
                    "amount": "50.00",
                    "status": "SUCCESS",
                },
            ],
        )
        assert_reconcile_output(csv_path, 15.00, 1, 0)


def check_equal_instant_tie_breaking() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        csv_path = write_csv(
            Path(tmp),
            "equal_instant.csv",
            [
                {
                    "tx_id": "tie-1",
                    "timestamp": "2026-01-01T12:00:00+02:00",
                    "amount": "10.00",
                    "status": "FAILED",
                },
                {
                    "tx_id": "tie-1",
                    "timestamp": "2026-01-01T10:00:00+00:00",
                    "amount": "42.50",
                    "status": "SUCCESS",
                },
            ],
        )
        assert_reconcile_output(csv_path, 42.50, 1, 0)


def check_nanosecond_precision() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        sample_csv = write_csv(
            tmp_dir,
            "nanosecond_sample.csv",
            [
                {
                    "tx_id": "tx1",
                    "timestamp": "2026-01-01T12:00:00.123456789+02:00",
                    "amount": "50.00",
                    "status": "SUCCESS",
                },
                {
                    "tx_id": "tx1",
                    "timestamp": "2026-01-01T10:00:00.123456100+00:00",
                    "amount": "99.00",
                    "status": "FAILED",
                },
            ],
        )
        assert_reconcile_output(sample_csv, 50.00, 1, 0)

        reverse_csv = write_csv(
            tmp_dir,
            "nanosecond_reverse.csv",
            [
                {
                    "tx_id": "tx2",
                    "timestamp": "2026-01-01T12:00:00.123456100+02:00",
                    "amount": "99.00",
                    "status": "FAILED",
                },
                {
                    "tx_id": "tx2",
                    "timestamp": "2026-01-01T10:00:00.123456789+00:00",
                    "amount": "30.00",
                    "status": "SUCCESS",
                },
            ],
        )
        assert_reconcile_output(reverse_csv, 30.00, 1, 0)


def check_randomized_generalization() -> None:
    offsets = [-480, -300, -180, 0, 60, 120, 330, 540]
    tx_id = f"tx-{secrets.token_hex(4)}"
    cents = RNG.randint(105, 99995)
    amt_dec = Decimal(cents) / Decimal(100)
    amt_str = f"{amt_dec:.2f}"

    offset_minutes = RNG.choice(offsets)
    utc_sec = int(datetime(2026, 2, 1, 0, 0, 0, tzinfo=timezone.utc).timestamp()) + RNG.randint(0, 86400 * 60)
    if offset_minutes == 0 and RNG.choice([True, False]):
        tz = timezone.utc
        tz_str = "Z"
    else:
        tz = timezone(timedelta(minutes=offset_minutes))
        sign = "+" if offset_minutes >= 0 else "-"
        mins = abs(offset_minutes)
        tz_str = f"{sign}{mins // 60:02d}:{mins % 60:02d}"

    dt_local = datetime.fromtimestamp(utc_sec, tz=timezone.utc).astimezone(tz)
    ts_str = f"{dt_local.strftime('%Y-%m-%dT%H:%M:%S')}{tz_str}"

    with tempfile.TemporaryDirectory() as tmp:
        csv_path = write_csv(
            Path(tmp),
            f"rand_{secrets.token_hex(4)}.csv",
            [
                {
                    "tx_id": tx_id,
                    "timestamp": ts_str,
                    "amount": amt_str,
                    "status": "SUCCESS",
                }
            ],
        )
        assert_reconcile_output(csv_path, float(amt_dec), 1, 0)


CHECKS = [
    ("bug1_cli_validation", 0.20, check_cli_validation),
    ("bug2_business_logic", 0.25, check_business_logic),
    ("bug3_timezone_aware_duplicates", 0.15, check_timezone_aware_duplicates),
    ("bug3_malformed_timestamps", 0.10, check_malformed_timestamps_ignored),
    ("bug3_equal_instant_tie_breaking", 0.10, check_equal_instant_tie_breaking),
    ("bug3_nanosecond_precision", 0.20, check_nanosecond_precision),
]

total_reward = 0.0
gate_passed = False
try:
    for name, weight, fn in CHECKS:
        try:
            fn()
            total_reward += weight
            print(f"PASS {name} (+{weight:.2f})")
        except Exception as exc:
            print(f"FAIL {name} (+0.00/{weight:.2f}): {exc}")

    try:
        check_randomized_generalization()
        gate_passed = True
        print("PASS anti_cheat_randomized_generalization (mandatory gate)")
    except Exception as exc:
        gate_passed = False
        print(f"FAIL anti_cheat_randomized_generalization (mandatory gate): {exc}")
finally:
    if not gate_passed:
        total_reward = 0.0
        print("GATE_OVERRIDE=0.00 (mandatory randomized generalization check failed)")
    total_reward = max(0.0, min(1.0, round(total_reward, 2)))
    REWARD_PATH.parent.mkdir(parents=True, exist_ok=True)
    REWARD_PATH.write_text(f"{total_reward:.2f}\n", encoding="utf-8")
    print(f"FINAL_REWARD={total_reward:.2f}")
PY
