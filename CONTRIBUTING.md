# Helping with Jambul

[Report a bug or suggest a feature](https://github.com/Nyetokid/Jambul/issues/new/choose). For a bug, include the Jambul and macOS versions, what you did and what happened instead. Check the [roadmap](docs/ROADMAP.md) for planned features.

Issues are public. Remove personal details from screenshots and logs. Please report security problems [privately](SECURITY.md). Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

This repository hosts downloads, documentation and issues. Documentation corrections are welcome. We no longer take pull requests for the app. The [0.11.0 source](https://github.com/Nyetokid/Jambul/tree/v0.11.0) remains available under its original terms.

## Keeping secrets out

Install [gitleaks](https://github.com/gitleaks/gitleaks) and run `./scripts/setup.sh` before committing. The hooks scan files, commits, messages and pushes. Keep private strings in `.git/info/private-patterns`, one per line. If the scan flags something, remove it rather than bypassing the hooks. Revoke any exposed credentials.

Make one change per branch from `main`. Keep the title and description short and in English. A maintainer squash-merges changes after CI passes.
