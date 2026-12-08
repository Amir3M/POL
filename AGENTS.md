# AMiR VPN builds and releases

- Use local builds and tests by default. Check the `Amir3M` account's GitHub Actions usage and included limits before asking Amir for approval to run any workflow. Include the reason for the run, the current usage you can verify, and the expected impact. Get explicit approval for each run or rerun.
- Before pushing, opening or updating a pull request, pushing a tag, or publishing a release, check which workflows the action can trigger. Keep unapproved runs from starting. `[skip ci]` is available for supported push and pull request events.
- Build and verify Android, Windows, and Linux installers outside GitHub Actions when possible. Publish the signed installers, update files and checksums directly as release assets in `Amir3M/POL`. Preserve the existing package names, signing keys, and update format.
- Keep final installers in GitHub Releases. If an approved workflow needs temporary artifacts, upload only the files needed for that run and use a short retention period.
