# Contributing to pg-backup-kit

Thank you for your interest in contributing to **pg-backup-kit**!

## Development Workflow

1. Fork the repository and create a feature branch:
   ```bash
   git checkout -b feat/your-feature
   ```
2. Keep changes focused, clean, and zero-bloat.
3. Run the local test suite before opening a Pull Request:
   ```bash
   bash -n bin/db-backup.sh && bash -n bin/db-restore.sh && python3 -m unittest discover -s tests -v
   ```
4. Commit with clear [Conventional Commits](https://www.conventionalcommits.org/) messages (e.g., `feat:`, `fix:`, `docs:`, `test:`).
5. Open a Pull Request describing the motivation and verification steps.

## Code of Conduct

Be respectful, constructive, and collaborative in all issues, discussions, and reviews.
