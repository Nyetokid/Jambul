# Publishing Jambul downloads

This repository hosts downloads and documentation. App releases after 0.11.0 are built separately. Never import app commits, trees, tags or source archives. Use a separate checkout for this repository.

1. Verify the app, its version, signature, ZIP contents, checksum and release notes before changing the public repository. Keep the files in a temporary directory outside this checkout.
2. On `main`, update `CHANGELOG.md`, the bug report version in `.github/ISSUE_TEMPLATE/bug_report.yml` and any changed documentation. Link new changelog entries to the release, not to code comparisons. Confirm `LICENSE` and `THIRD_PARTY_NOTICES.md` match the packaged files. Run `./scripts/setup.sh` on a fresh clone. Commit and push to `main`: the ruleset lets the organization's owners push without a pull request.
3. In this checkout only, tag the pushed documentation commit. Use `version` without the `v` and `stage` for the directory holding the verified files. Check `git remote -v` first. `scan.sh release` refuses a ZIP that holds anything but the app, license and notices, or that names a home folder other than the CI runner's, a private pattern or a token.

   ```sh
   set -e
   zip="Jambul-$version.zip"
   git switch main
   git fetch origin main
   git merge --ff-only origin/main
   target=$(git rev-parse origin/main)
   test "$(git rev-parse HEAD)" = "$target"
   test -z "$(git status --porcelain)"
   (cd "$stage" && shasum -a 256 -c "$zip.sha256")
   scripts/scan.sh text "$stage/notes.md"
   scripts/scan.sh release "$stage/$zip"
   git tag -a "v$version" -m "Jambul $version" "$target"
   git push origin "v$version"
   gh release create "v$version" --repo Nyetokid/Jambul --verify-tag \
     "$stage/$zip" "$stage/$zip.sha256" --title "Jambul $version" --notes-file "$stage/notes.md"
   ```

4. Verify the public ZIP and checksum. The [website notification](../.github/workflows/notify-website.yml) runs when the release is published. Check that [jambul.web.id](https://jambul.web.id) offers the right version. If the notification is unavailable, the site catches up at its daily rebuild.

Never move or delete an existing release tag. GitHub's automatic source archives for new releases contain this repository's documentation and tools, not the app.
