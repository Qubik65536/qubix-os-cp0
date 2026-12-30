# Release Checklist

This page has the steps for publishing a version of Qubix OS. [Updates and Images](3-system/21-updates-and-images.md) explains what each part does.

Only the owner says yes to a version tag. A tag publishes at once, and every device with the APT repository gets that version.

## Before the Tag

1. **Set the version.** Write it into [VERSION](../../VERSION), and nowhere else. Then let the copies follow:

   ```sh
   python3 scripts/version.py --sync
   ```

   It changes the two manifests of Zig, and the names and links of the downloads in the guides. Sentences about a version, such as "This is the first release", are yours to look at.
2. **Write the changes** into [CHANGELOG.md](../../CHANGELOG.md), under a heading with the version. `python3 scripts/version.py` stops without it.
3. **Look at the texts.** The page of the release shows [release-notes.md](../../packaging/release-notes.md), and each emulator download has [its own README](../../packaging/emulator-readme.txt).
4. **Decide on `min_upgrade_from`** in [generate-release-manifest.py](../../scripts/generate-release-manifest.py). It stays as it is unless this version can't read the files of an older one. The APT repository isn't published without a valid one.
5. **See that the build is green** on `main`, above all these two jobs:
   - **upgrade from 0.1.0** installs the released 0.1.0, updates it to this package, saves and restores the files of a user, goes back to the released package and forward again, removes and purges. It must not say that it was skipped. When a version has been out for a while, add it to the list `older` in [build.yml](../../.github/workflows/build.yml).
   - **scripts of updates and releases** tests the tools and the site.
6. **Rehearse it.** Open **Actions**, choose **release**, and press **Run workflow**. It builds the downloads and keeps them with the run, and publishes nothing. `release-manifest` has to name the version and the package.
7. **Try the package on a device** with [Test 22](6-hardware-tests.md#22-updates-and-backups).

## Before the First Release with the APT Repository

These are done once:

- The secrets `APT_GPG_PRIVATE_KEY`, `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_API_TOKEN` are set in the settings of the repository on GitHub. The token may edit Workers and the routes of the three domains. The private key has no password. Without one of the three the workflow **apt-repo** fails, except in a fork.
- The three domains are zones of that Cloudflare account, and have no DNS record named `apt` yet. The deployment makes it.
- Cloudflare doesn't ask visitors of these domains to prove that they are people. `apt` can't answer.
- **Start the workflow apt-repo by hand once before the tag.** It lists 0.1.0, and shows whether the key, the token and the domains work.

## The Tag

Push the tag, such as `v0.1.0`. The [release workflow](../../.github/workflows/release.yml) stops if it isn't the version of `VERSION`. It publishes the release with the package, its `.sha256` file and `release-manifest.json`, and then calls [apt-repo](../../.github/workflows/apt-repo.yml).

## After the Tag

1. **See that the job apt is green.** Its last step, **Check the three addresses**, asks `apt.qubik65536.top`, `apt.ixor.tech` and `apt.qubik.top` for the key, the manifest with its signature and the signed index, and follows the redirect of the package. A new domain can take some minutes.
2. **Ask on a device:**

   ```sh
   sudo apt update
   apt policy qubix-os
   qubix-update --check
   ```

   Both name the new version. Older ones are in the list of `apt policy` too.
3. If the job failed, start the workflow **apt-repo** by hand. It builds the same again from the releases.

## When a Release Is Bad

- **Publish a fixed version with a higher number.** `apt` never goes back by itself, so taking a release away helps only those who haven't updated.
- Until then, mark the bad release as a *prerelease* on GitHub and start **apt-repo** by hand. The repository then offers the version before.
- Users go back with `sudo qubix-update --rollback`. Whoever has only used `apt` has [nothing to go back to](../1-using-qubix-os/8-update-back-up-and-recover.md#what-rollback-installs), and installs an older package with `--file`.

**The key ends on Dec 27, 2029.** Before that, extend it, replace [the public key](../../packaging/apt/qubix-os-archive-keyring.asc) and its checksum in [test_qubix.ml](../../scripts/qubix/test/test_qubix.ml), and publish a release early enough that devices get it through the old key.

**Back:** [Changing Qubix OS](README.md)
