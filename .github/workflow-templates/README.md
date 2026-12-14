# Inactive workflows

These YAMLs do not run in this directory. The release template deliberately fails until `scripts/build-release.sh` implements signing, notarization, stapling and verification with owner-configured secrets. Configure the protected release environment and ensure workflow can only be run from trusted refs; verify tag ancestry and tested commit, separate read-only build and write-only publish permissions when implementing. Do not activate or publish until reviewed. No paid credentials or automatic unsigned releases in this starter. See docs/GITHUB.md.
