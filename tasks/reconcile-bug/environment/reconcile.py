import csv
import json
import sys
from decimal import Decimal


def reconcile(csv_path: str) -> dict[str, float | int]:
    latest_records: dict[str, dict[str, str]] = {}

    with open(csv_path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            tx_id = row["tx_id"].strip()
            if tx_id not in latest_records or row["timestamp"].strip() > latest_records[tx_id]["timestamp"].strip():
                latest_records[tx_id] = row

    total_valid_amount = Decimal("0")
    valid_count = 0
    failed_count = 0

    for row in latest_records.values():
        status = row["status"].strip()
        if status == "SUCCESS":
            valid_count += 1
            total_valid_amount += Decimal(row["amount"].strip())
        else:
            failed_count += 1

    return {
        "total_valid_amount": float(total_valid_amount),
        "valid_count": valid_count,
        "failed_count": failed_count,
    }


def main() -> None:
    if len(sys.argv) != 2:
        print("Usage: python reconcile.py <csv_path>")
        sys.exit(0)

    result = reconcile(sys.argv[1])
    print(json.dumps(result))


if __name__ == "__main__":
    main()
