# REFS-PUBLIC.md

Public external references for `dot-github` (the `casonk/.github` repo).

## GitHub Actions (pinned in reusable workflows)

| Action | Pin | Purpose |
|---|---|---|
| `actions/checkout` | `@v6` | Repository checkout |
| `actions/setup-python` | `@v6` | Python environment setup |
| `actions/upload-artifact` | `@v4` | Artifact storage (CI outputs) |
| `actions/download-artifact` | `@v4` | Artifact retrieval (publish job) |
| `pypa/gh-action-pypi-publish` | `@release/v1` | OIDC-based PyPI publishing |
| `ruby/setup-ruby` | `@v1` | Ruby/Jekyll environment setup |

## External Services

| Service | URL | Purpose |
|---|---|---|
| PyPI | https://pypi.org | Python package registry |
| Gitleaks | https://github.com/gitleaks/gitleaks | Secret detection CLI and action |
| endoflife.date | https://endoflife.date/api/python.json | Python release and end-of-life feed used to resolve the reusable CI matrix |

## Security Tooling

| Tool | Version | Purpose |
|---|---|---|
| Gitleaks CLI | `8.30.1` | Full-history secret scan with optional baseline support |
