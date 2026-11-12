# pg-backup-kit

Production-ready **PostgreSQL & MySQL automated backup, SHA-256 integrity verification, optional AES-256-CBC encryption, and Grandfather-Father-Son (GFS) retention toolkit** — runnable natively on Linux or via Docker.

## Features

- **PostgreSQL & MySQL Support** — Unified `bin/db-backup.sh` and `bin/db-restore.sh` workflow.
- **SHA-256 Integrity Sidecars** — Every backup emits a `.sha256` checksum verified before restore and auditable in batch via `src/retention.py verify`.
- **Optional OpenSSL AES-256-CBC Encryption** — Set `BACKUP_ENCRYPTION_KEY` to encrypt dumps at rest using PBKDF2 key derivation.
- **GFS Retention Policy** — Pure Python zero-dependency pruner keeps `KEEP_DAILY`, `KEEP_WEEKLY`, and `KEEP_MONTHLY` snapshots automatically while cleaning expired archives and sidecars.
- **Safe `--dry-run` Restore Verification** — Validate decryption, decompression, and SQL line count without touching live databases.
- **Docker & Webhook Ready** — Includes `Dockerfile`, `docker-compose.yml`, and optional Discord/Slack webhook alerts.

## Quick Start

```bash
cp .env.example .env
# Edit .env with your database credentials

# Run a backup
set -a && source .env && set +a
bash bin/db-backup.sh

# Verify all stored backup checksums
python3 src/retention.py verify ./backups

# Dry-run restore verification
bash bin/db-restore.sh ./backups/app_production_20261020_020000.sql.gz --dry-run
```

## Running Tests

```bash
bash -n bin/db-backup.sh && bash -n bin/db-restore.sh
python3 -m unittest discover -s tests -v
```

## License

MIT © 2026 Indra Setya Ari Irawan
