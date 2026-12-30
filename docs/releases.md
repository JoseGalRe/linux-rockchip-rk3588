# Publishing immutable kernel prereleases

**Build kernel** produces Arch Linux ARM packages from `6.12.y`, `6.1.y` or both. The default build only uploads Actions artifacts. With **Publish release** checked, the workflow verifies the SSH signature on the selected `main` packaging commit. The lightweight release tag points to that commit and has no separate signature. GitHub locks the tag and assets on publication. Packages have no OpenPGP signatures or pacman repository indexes. See [manual installation](device.md#manual-installation) to use the published packages.

## One-time setup

1. Publish the independent `main` history only after reviewing its initial signed commit. Confirm the remote has no conflicting `main`. Keep `6.1.y` and `6.12.y` intact. Set the GitHub default branch to `main` for manual and scheduled workflows. Review inherited workflows on the two source branches separately.
2. Protect `main`, both kernel branches, the `6.1.*-*` and `6.12.*-*` tags and the `release` environment. Only trusted maintainers should update kernel branches: the workflow builds their tips without checking their signatures. Allow the publish job to create tags and forbid moving or deleting them. Require approval for the environment where available. Review who can edit workflows and repository variables.
3. Set the **repository variable** `RELEASE_ALLOWED_SIGNERS` to the trusted Git SSH public key(s) in `allowed_signers` format: `maintainer@example.org namespaces="git" <key-type> <base64-public-key>`. Verify the fingerprint independently. Never put a private key or hardware token credential in it.
4. [Enable release immutability](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/prevent-release-changes) **before** publishing. The publish job uses the built-in `GITHUB_TOKEN` with `contents: write`. Keep signing keys off the runner.

## Publish

1. Push reviewed changes to the desired kernel branches. Set `EXTRAVERSION = -josegalre.N` in each selected Makefile, increasing `N` for a new build of the same base version. Keep the packaging commit signed on `main`.
2. Open **Actions → Build kernel → Run workflow** on `main`. Choose `6.1`, `6.12` or `both`, check **Publish release** and optionally supply notes. With `both`, the two series publish independently with the same notes. A failure in one series does not cancel the other. Only one publish job per series can execute at a time.
3. Review the commit and automatic tag in each verification job. The job pins the branch tip, computes the archive's SHA-256 and derives `pkgver-pkgrel` from its Makefile. For example, Linux `6.1.172` with `EXTRAVERSION = -josegalre.1` produces tag `6.1.172-1`. Both Actions modes use that commit and hash even if the branch advances. Only local builds need updated pins in `packages/targets`.
4. Before approving the `release` environment, download the Actions artifacts from this run, verify the manifests and review the exact packages against [device.md](device.md). **Without a required reviewer, dispatch authorizes automatic publication.**
5. The publish job validates each selected kernel and headers pair, source archive, config, recipe and manifest. It creates or resumes a draft and checks all remote asset digests. Once they match, it creates and verifies the tag, then publishes the prerelease. After publication it verifies `immutable: true`, the tag and the digests. Confirm the **Immutable** badge on GitHub.

Download `*.pkg.tar.zst` from the release assets. Each release includes the kernel, headers, full kernel source, recipe, effective config, `SHA256SUMS-<series>` and `release-targets.txt`. The latter records the series, upstream branch, package name, base version, fork SHA, archive SHA-256 and `pkgrel`, in that order. Retain the corresponding sources and build inputs. GitHub's automatic source archive for `main` contains only the packaging tree.

## Retry and recovery

- **Draft:** retry the failed job with the same selection and commits. A full rerun resolves branch tips again. If the draft already contains a different `release-targets.txt`, publication stops for review. Only missing, incomplete or changed files are uploaded. A draft targeting another packaging commit or containing unexpected assets also blocks publication.
- **Tag created, publication failed:** tag creation and publication are separate requests. A retry reuses a lightweight tag only if it points directly to the same verified commit. The workflow never moves a tag. An annotated tag or a conflicting commit requires a different version.
- **Published:** select the series with the same kernel and `main` commits. After deriving the tag, the workflow skips compilation, compares the source metadata with `release-targets.txt` and verifies the original manifest against GitHub's asset digests. Supplying notes updates only the notes. Leaving notes blank preserves them. To publish changed sources or packages for the same base version, increment `N` in `EXTRAVERSION`.
- **Testing an existing tag after `main` changes:** leave **Publish release** unchecked. This rebuilds the branch tip without touching the existing tag. A publish run rejects a tag pointing to a different packaging commit.
- **Unconfirmed protection:** if immutability is disabled, the workflow detects it only after publication. The job fails and the release remains public. Inspect GitHub before distributing anything. Never move the tag to repair it.

Run `bash tests/check-release.sh` with Bash and `jq` for offline checks. The tests simulate GitHub CLI and require no credentials or network access. The release runner uses `gh` for authenticated GitHub operations and `jq` to validate the API responses.

## Future offline signing

`scripts/sign-repo.sh` remains a local tool for preparing a separate signed snapshot. It takes a fresh directory of reviewed build assets and the full OpenPGP v4 fingerprint. It signs the packages, manifests and pacman indexes using GnuPG and `repo-add`. Plan a separate publication with all signatures and indexes attached before the release becomes immutable. They cannot be added to a published prerelease.
