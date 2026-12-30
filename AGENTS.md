# Working on main

Read `README.md` for the branch model and test commands. If `.local/BUSTER.md` exists, read it before resuming the handoff or planning device tests. Keep `.local/` private.

- Change source pins and base versions in `packages/targets`. José commits `EXTRAVERSION = -josegalre.N` manually in each kernel branch. Derive `pkgrel` from that Makefile. Regenerate the recipe in an empty directory. Run `bash tests/check.sh` for packaging changes and `tests/check-sources.sh` with both archives for source or DT changes.
- Keep the kernel histories on their own branches. Review upstream differences manually. A clean compile does not establish RKNPU, GPU, eMMC or boot compatibility.
- For publication, read `docs/releases.md`. Keep private keys outside Actions. Obtain explicit approval before commits, tags, pushes, releases, installs or boot changes. Verify signed commits and annotated tags.
- Before any hardware test, follow `docs/device.md`. Preserve the working kernel, DTB, boot entry and recovery path.
