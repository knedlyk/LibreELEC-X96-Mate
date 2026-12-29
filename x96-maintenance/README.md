# X96 Mate monthly LibreELEC builds

Place this directory at `x96-maintenance/` in the customized LibreELEC.tv
checkout. This automation is intended for Arch Linux, the existing
`x96-mate-custom` branch, LibreELEC 13.0/H616/aarch64, and
`knedlyk/LibreELEC-X96-Mate`. Build as a normal user, not root.

The script uses the existing UWE5622 package and its checked-in
`payload.sha256`. Missing or invalid ignored payload files are recreated from
pinned source URLs and verified before use. Binary payload files are not meant
to be committed into Git.

## First use

1. Install host tools: `sudo pacman -S --needed github-cli squashfs-tools dtc kmod`.
2. Commit the intended custom source changes, package, patches and this
   directory. Inspect `git status --short` and your staged changes first.
   Do not add images, source caches, payload blobs, logs, or credentials.
3. Ensure Git remotes `upstream` and `x96` point to these exact HTTPS URLs:
   - `https://github.com/LibreELEC/LibreELEC.tv.git`
   - `https://github.com/knedlyk/LibreELEC-X96-Mate.git`
4. Authenticate with `gh auth login --hostname github.com --git-protocol https`
   and `gh auth setup-git`. Push the custom branch once using
   `git push -u x96 x96-mate-custom`. The repository's main branch remains
   the public README/update index.
5. Test without merging new upstream changes or publishing:
   `SYNC_UPSTREAM=0 PUBLISH=0 bash x96-maintenance/monthly-build.sh`.
   Inspect the resulting image and test on a spare SD card.
6. Confirm distribution permissions for firmware and the patched Bluetooth
   helper, including any source-code and license obligations, before enabling
   public image uploads. A publicly downloadable binary is not by itself
   evidence of redistribution permission.
7. For the first actual publication:
   `SYNC_UPSTREAM=0 PUBLISH=1 bash x96-maintenance/monthly-build.sh`.
   This intentionally creates a new build with the committed source revision.
   A successful upload creates a prerelease and updates main/releases.json.

## Scheduled build

From the repository root:

```bash
mkdir -p ~/.config/systemd/user ~/.local/bin ~/.config
ln -sfn "$(pwd)/x96-maintenance/monthly-build.sh" ~/.local/bin/x96-monthly
install -m 0644 x96-maintenance/x96-monthly.service ~/.config/systemd/user/
install -m 0644 x96-maintenance/x96-monthly.timer ~/.config/systemd/user/
cat > ~/.config/x96-monthly.env <<'CONF'
PUBLISH=0
SYNC_UPSTREAM=1
THREADCOUNT=1
CONCURRENCY_MAKE_LEVEL=2
MIN_FREE_GIB=15
CONF
chmod 600 ~/.config/x96-monthly.env
systemctl --user daemon-reload
systemctl --user enable --now x96-monthly.timer
systemctl --user list-timers x96-monthly.timer
```

Set `PUBLISH=1` in the environment file only after an authorized and successful
publication test. With persistent timers, a missed run is triggered when
the user service manager is next running. To enable it when logged out,
use `sudo loginctl enable-linger "$USER"` if desired. A powered-off computer
does not compile; the timer does not force the computer to wake from sleep.

Manual run: `systemctl --user start --no-block x96-monthly.service`.
Logs: `journalctl --user -u x96-monthly.service -f`.

## Release channel

After successful publication, the update index is at
https://raw.githubusercontent.com/knedlyk/LibreELEC-X96-Mate/main/releases.json .
In LibreELEC, add that URL as a custom update channel and verify that the
H616 X96-Mate builds appear. Keep device updates in manual mode initially.
Only the six newest entries are kept in the index; GitHub releases are not
deleted. Assets are hosted in GitHub Releases, not the Git source tree.
The index follows the LibreELEC/release-scripts documented layout, and
must still be checked in the actual LibreELEC 13 update client.

## Failure behavior

A dirty checkout, merge conflict, changed major version, insufficient disk,
failed build, wrong modules, missing HDMI/IR configuration, invalid archive or
failed upload stops automation. The index is not advanced until the release
is published. If upload or index publication fails after the tag/draft is
created, inspect GitHub and correct the problem manually; older releases and
the previous index remain intact. No force pushes, automatic resets, or
release deletions are performed.

The automation verifies build artifacts, not physical hardware operation.
Development images are marked prereleases. Kernel/driver changes may require
manual porting before a future monthly build succeeds.
