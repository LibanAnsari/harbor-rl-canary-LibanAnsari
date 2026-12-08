# Payment Reconciliation

You are given a Python CLI program at `/app/reconcile.py` that processes payment transaction records from a CSV file.

## Input

The input is a CSV file containing these columns:

- `tx_id`: Transaction identifier.
- `timestamp`: Transaction timestamp, including timezone information.
- `amount`: Transaction amount.
- `status`: Transaction status.

The program must accept exactly one CSV file path as a command-line argument. If it is invoked with a missing or extra argument, it must print a usage message to standard error and exit with a non-zero status code.

A sample CSV file is available at `/app/sample_transactions.csv` for testing.

## Business Rules

1. Transactions with status `SUCCESS` are valid.
2. Transactions with status `FAILED` must be counted as failed.
3. Transactions with status `PENDING` must not be counted as valid or failed.
4. If a transaction ID appears more than once, only the record with the latest timestamp should be considered.
5. Timestamps must be compared correctly, including when they have different timezone offsets.
6. The total valid amount is the sum of the amounts of all valid transactions after duplicate resolution.
7. If a transaction row contains a timestamp that cannot be parsed as a valid ISO 8601 timestamp, the entire row must be ignored. Such a row must not crash the program or replace another valid record with the same transaction ID.
8. If multiple records for the same transaction ID have timestamps representing exactly the same instant, the record appearing later in the CSV must be considered the latest record.
9. Timestamps may contain fractional seconds with up to nine digits of precision. Duplicate transaction records must be compared using their full timestamp precision, including fractional seconds and timezone offsets. The later CSV row wins only when two timestamps represent exactly the same instant.

## Output

Print a valid JSON object containing exactly these fields:

- `total_valid_amount`: Sum of valid transaction amounts.
- `valid_count`: Number of valid transactions.
- `failed_count`: Number of failed transactions.

The JSON must be printed to standard output.