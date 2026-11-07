"""Unit tests for pg-backup-kit GFS retention pruning and SHA-256 integrity verification."""

from __future__ import annotations

from datetime import datetime, timedelta
from pathlib import Path
import tempfile
import unittest

from src.retention import discover_backups, main, select_gfs_retention, sha256_file, verify_directory


class TestRetentionAndVerification(unittest.TestCase):
    def test_gfs_retention_prunes_old_daily_while_preserving_weekly_and_monthly(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = datetime(2026, 10, 20, 2, 0, 0)
            # Create 45 daily backups
            for days_ago in range(45):
                ts = (base - timedelta(days=days_ago)).strftime("%Y%m%d_%H%M%S")
                f = root / f"appdb_{ts}.sql.gz"
                f.write_bytes(b"fake-gz-data")
                (root / f"appdb_{ts}.sql.gz.sha256").write_text(f"{sha256_file(f)}  {f.name}\n", encoding="utf-8")

            items = discover_backups(root, prefix="appdb")
            self.assertEqual(len(items), 45)

            kept, deleted = select_gfs_retention(items, keep_daily=7, keep_weekly=4, keep_monthly=3)
            self.assertGreaterEqual(len(kept), 7)
            self.assertLess(len(kept), 15)
            self.assertEqual(len(kept) + len(deleted), 45)

            # Execute actual prune via CLI
            rc = main(["prune", str(root), "--prefix", "appdb", "--keep-daily", "7", "--keep-weekly", "4", "--keep-monthly", "3"])
            self.assertEqual(rc, 0)
            remaining = discover_backups(root, prefix="appdb")
            self.assertEqual(len(remaining), len(kept))

            verified, errors = verify_directory(root)
            self.assertEqual(errors, [])
            self.assertEqual(verified, len(kept))

    def test_verify_detects_tampered_backup(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archive = root / "prod_20261018_030000.sql.gz"
            archive.write_bytes(b"original-payload")
            (root / f"{archive.name}.sha256").write_text(
                f"{sha256_file(archive)}  {archive.name}\n", encoding="utf-8"
            )
            self.assertEqual(main(["verify", str(root)]), 0)

            # Corrupt archive bytes
            archive.write_bytes(b"tampered-payload")
            self.assertEqual(main(["verify", str(root)]), 2)


if __name__ == "__main__":
    unittest.main()
