#!/usr/bin/env python3
"""Zero-dependency GFS (Grandfather-Father-Son) backup retention pruner & SHA-256 verifier."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime
import hashlib
from pathlib import Path
import re
import sys

TIMESTAMP_RE = re.compile(r"^(?P<prefix>.+)_(?P<ts>\d{8}_\d{6})\.sql\.gz(?:\.enc)?$")


@dataclass(frozen=True)
class BackupItem:
    path: Path
    prefix: str
    created_at: datetime


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def discover_backups(directory: Path, prefix: str | None = None) -> list[BackupItem]:
    items: list[BackupItem] = []
    if not directory.is_dir():
        return items
    for entry in directory.iterdir():
        if not entry.is_file():
            continue
        m = TIMESTAMP_RE.match(entry.name)
        if not m:
            continue
        if prefix and m.group("prefix") != prefix:
            continue
        created = datetime.strptime(m.group("ts"), "%Y%m%d_%H%M%S")
        items.append(BackupItem(path=entry, prefix=m.group("prefix"), created_at=created))
    items.sort(key=lambda b: b.created_at, reverse=True)
    return items


def select_gfs_retention(
    items: list[BackupItem],
    keep_daily: int = 7,
    keep_weekly: int = 4,
    keep_monthly: int = 6,
) -> tuple[list[BackupItem], list[BackupItem]]:
    """Return (keep_items, delete_items) using newest-first Grandfather-Father-Son buckets."""
    ordered = sorted(items, key=lambda b: b.created_at, reverse=True)
    kept_paths: set[Path] = set()

    daily_buckets: set[str] = set()
    weekly_buckets: set[tuple[int, int]] = set()
    monthly_buckets: set[tuple[int, int]] = set()

    for item in ordered:
        dt = item.created_at
        day_key = dt.strftime("%Y-%m-%d")
        iso_year, iso_week, _ = dt.isocalendar()
        week_key = (iso_year, iso_week)
        month_key = (dt.year, dt.month)

        keep = False
        if len(daily_buckets) < keep_daily and day_key not in daily_buckets:
            daily_buckets.add(day_key)
            keep = True
        if len(weekly_buckets) < keep_weekly and week_key not in weekly_buckets:
            weekly_buckets.add(week_key)
            keep = True
        if len(monthly_buckets) < keep_monthly and month_key not in monthly_buckets:
            monthly_buckets.add(month_key)
            keep = True

        if keep:
            kept_paths.add(item.path)

    kept = [i for i in ordered if i.path in kept_paths]
    deleted = [i for i in ordered if i.path not in kept_paths]
    return kept, deleted


def verify_directory(directory: Path) -> tuple[int, list[str]]:
    """Verify all *.sha256 sidecar files in directory. Returns (verified_count, errors)."""
    verified = 0
    errors: list[str] = []
    for sha_file in sorted(directory.glob("*.sha256")):
        line = sha_file.read_text(encoding="utf-8").strip().splitlines()
        if not line:
            errors.append(f"{sha_file.name}: empty checksum file")
            continue
        parts = line[0].split()
        if len(parts) < 2:
            errors.append(f"{sha_file.name}: malformed checksum entry")
            continue
        expected_hash, target_name = parts[0].lower(), parts[-1].lstrip("*")
        target_path = directory / target_name
        if not target_path.is_file():
            errors.append(f"{target_name}: missing archive referenced by {sha_file.name}")
            continue
        actual_hash = sha256_file(target_path)
        if actual_hash != expected_hash:
            errors.append(f"{target_name}: SHA-256 mismatch (expected {expected_hash[:12]}..., got {actual_hash[:12]}...)")
        else:
            verified += 1
    return verified, errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="retention.py", description="GFS backup pruner & SHA-256 verifier")
    sub = parser.add_subparsers(dest="command", required=True)

    p_prune = sub.add_parser("prune", help="Apply GFS retention policy to a backup directory")
    p_prune.add_argument("directory", type=Path)
    p_prune.add_argument("--prefix", default=None)
    p_prune.add_argument("--keep-daily", type=int, default=7)
    p_prune.add_argument("--keep-weekly", type=int, default=4)
    p_prune.add_argument("--keep-monthly", type=int, default=6)
    p_prune.add_argument("--dry-run", action="store_true")

    p_verify = sub.add_parser("verify", help="Verify all SHA-256 checksum sidecars in a directory")
    p_verify.add_argument("directory", type=Path)

    args = parser.parse_args(argv)

    if args.command == "prune":
        items = discover_backups(args.directory, prefix=args.prefix)
        kept, to_delete = select_gfs_retention(
            items,
            keep_daily=args.keep_daily,
            keep_weekly=args.keep_weekly,
            keep_monthly=args.keep_monthly,
        )
        for item in to_delete:
            if not args.dry_run:
                item.path.unlink(missing_ok=True)
                sha_sidecar = Path(str(item.path) + ".sha256")
                sha_sidecar.unlink(missing_ok=True)
        mode = "DRY-RUN" if args.dry_run else "PRUNED"
        print(f"[{mode}] Kept {len(kept)} backup(s), removed {len(to_delete)} expired backup(s).")
        return 0

    verified, errors = verify_directory(args.directory)
    if errors:
        for err in errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 2
    print(f"[OK] Verified {verified} backup archive(s) with valid SHA-256 checksums.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
