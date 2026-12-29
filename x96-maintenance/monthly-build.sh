#!/usr/bin/env bash
# X96 Mate monthly LibreELEC build and optional GitHub publication.
# Install as x96-maintenance/monthly-build.sh inside the LibreELEC.tv Git checkout.
set -Eeuo pipefail
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1
repo=knedlyk/LibreELEC-X96-Mate
branch=x96-mate-custom
publish=${PUBLISH:-0}
sync_upstream=${SYNC_UPSTREAM:-1}
root=$(git -C "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" rev-parse --show-toplevel)
cd "$root"
state=${XDG_STATE_HOME:-$HOME/.local/state}/x96-monthly
mkdir -p "$state"
exec 9>"$state/lock"
flock -n 9 || { echo "Another X96 build is running" >&2; exit 75; }
work=$(mktemp -d "$state/run.XXXXXXXX")
trap 'rc=$?; rm -rf -- "$work"; if (( rc != 0 )); then echo "X96 build failed (exit $rc); inspect the journal/log." >&2; fi' EXIT
trap 'echo "Failed at line $LINENO" >&2' ERR

die() { echo "ERROR: $*" >&2; exit 1; }
[[ "$publish" == 0 || "$publish" == 1 ]] || die 'PUBLISH must be 0 or 1'
[[ "$sync_upstream" == 0 || "$sync_upstream" == 1 ]] || die 'SYNC_UPSTREAM must be 0 or 1'
[[ $(git branch --show-current) == "$branch" ]] || die "Switch to $branch first"
[[ -z $(git status --porcelain) ]] || die "Git checkout is not clean. Commit intended changes or move local logs out of the repo."
for tool in git curl python3 make flock sha256sum unsquashfs fdtget modinfo; do
    command -v "$tool" >/dev/null || die "Required tool missing: $tool"
done
if [[ "$publish" == 1 ]]; then
    command -v gh >/dev/null || die 'Install GitHub CLI (github-cli)'
    gh auth status --hostname github.com
    [[ $(git remote get-url x96) == "https://github.com/$repo.git" ]] || die 'Unexpected x96 remote URL'
    # Never overwrite unpublished remote source changes.
    git fetch x96 "$branch"
    git merge-base --is-ancestor FETCH_HEAD HEAD || die "Remote $branch has changes: reconcile them manually"
fi

if [[ "$sync_upstream" == 1 ]]; then
    case "$(git remote get-url upstream)" in
        https://github.com/LibreELEC/LibreELEC.tv.git|https://github.com/LibreELEC/LibreELEC.tv) ;;
        *) die 'Unexpected upstream remote URL' ;;
    esac
    git fetch --no-tags upstream refs/heads/master:refs/remotes/upstream/master
    if ! git merge --no-edit upstream/master; then
        git merge --abort || true
        die 'Upstream merge failed; resolve conflicts manually. No release published.'
    fi
fi
commit=$(git rev-parse HEAD)
echo "Building source commit $commit"
min_free=${MIN_FREE_GIB:-15}
[[ "$min_free" =~ ^[0-9]+$ ]] || die 'MIN_FREE_GIB must be an integer'
available=$(df -Pk "$root" | awk 'NR==2 {print $4}')
(( available >= min_free * 1024 * 1024 )) || die "Less than ${min_free} GiB free on the build filesystem"

# Recreate ignored binary payloads from pinned sources, only if necessary.
pkg="$root/packages/linux-drivers/uwe5622-x96"
[[ -f "$pkg/payload.sha256" ]] || die 'Missing payload.sha256'
if ! (cd "$pkg" && sha256sum -c payload.sha256); then
    payload="$work/payload"
    mkdir -p "$payload/firmware" "$payload/bluetooth"
    fw=https://raw.githubusercontent.com/armbian/firmware/612bc7cc0e3539ea89c659049b7d8432e2de8ed7/uwe5622
    bt=https://raw.githubusercontent.com/orangepi-xunlong/firmware/dc163b0ed2e0272d9ee31977a0e0a04884f0ae61
    host=https://raw.githubusercontent.com/armbian/build/567a310bf74792331243810188a8b42de686d153/packages/blobs/bt/hciattach
    download() { curl --fail --location --retry 3 --connect-timeout 20 --output "$2" "$1"; }
    download "$fw/wcnmodem.bin" "$payload/firmware/wcnmodem.bin"
    download "$fw/wifi_2355b001_1ant.ini" "$payload/firmware/wifi_2355b001_1ant.ini"
    download "$bt/bt_configure_pskey.ini" "$payload/firmware/bt_configure_pskey.ini"
    download "$bt/bt_configure_rf.ini" "$payload/firmware/bt_configure_rf.ini"
    download "$host/hciattach_opi_arm64" "$work/hciattach-original"
    python3 - "$work" <<'PY'
from pathlib import Path
import re, sys
w = Path(sys.argv[1])
p = w / "payload/firmware/bt_configure_pskey.ini"
data, count = re.subn(rb'(?m)^([ \t]*feature_set[ \t]*=[ \t]*0xBF,[ \t]*)0xFF', rb'\g<1>0xFE', p.read_bytes())
assert count == 1
p.write_bytes(data)
data = (w / "hciattach-original").read_bytes()
old, new = b"/sys/class/addr_mgt/addr_bt\x00", b"/run/x96/addr_bt\x00"
assert data.count(old) == 1 and len(new) <= len(old)
p = w / "payload/bluetooth/hciattach_opi"
p.write_bytes(data.replace(old, new.ljust(len(old), b"\x00")))
p.chmod(0o755)
PY
    (cd "$work" && sha256sum -c "$pkg/payload.sha256")
    mkdir -p "$pkg/payload"
    cp -a "$payload/." "$pkg/payload/"
fi
(cd "$pkg" && sha256sum -c payload.sha256)
[[ -z $(git status --porcelain) ]] || die 'Firmware payload is not ignored, or tracked files changed'

# Do not reuse stale output if the build fails or produces no new image.
touch "$work/build-start"
env PROJECT=Allwinner DEVICE=H616 ARCH=aarch64 UBOOT_SYSTEM=x96-mate \
    THREADCOUNT="${THREADCOUNT:-1}" CONCURRENCY_MAKE_LEVEL="${CONCURRENCY_MAKE_LEVEL:-2}" \
    make image
[[ $(git rev-parse HEAD) == "$commit" ]] || die 'Source revision changed during compilation'
[[ -z $(git status --porcelain) ]] || die 'Source checkout changed during compilation'
mapfile -d '' -t images < <(find target -maxdepth 1 -type f -name 'LibreELEC-H616.aarch64-13.0-*-x96-mate.img.gz' -newer "$work/build-start" -print0)
(("${#images[@]}" == 1)) || die "Expected exactly one new H616 13.0 X96 Mate image, found ${#images[@]}"
img=$(realpath "${images[0]}")
base=${img%.img.gz}
tarfile=$base.tar
system=$base.system
[[ -s "$tarfile" && -s "$system" ]] || die 'Matching tar or SYSTEM is missing'
[[ "$tarfile" -nt "$work/build-start" && "$system" -nt "$work/build-start" ]] || die 'Matching output is stale'
(
  cd "$(dirname "$img")"
  for f in "${img##*/}" "${tarfile##*/}"; do
      test -s "$f.sha256"
      sha256sum -c "$f.sha256"
  done
)
gzip -t "$img"
tar -tf "$tarfile" > "$work/tar.list"
archive_name=${base##*/}
kernel="$base.kernel"
[[ -s "$kernel" && "$kernel" -nt "$work/build-start" ]] || die 'Matching kernel is missing or stale'
for component in SYSTEM KERNEL; do
    member="$archive_name/target/$component"
    grep -Fxq "$member" "$work/tar.list" || die "Update tar missing $member"
    if [[ "$component" == SYSTEM ]]; then original="$system"; else original="$kernel"; fi
    actual=$(tar -xOf "$tarfile" "$member" | sha256sum | cut -d ' ' -f1)
    expected=$(sha256sum "$original" | cut -d ' ' -f1)
    [[ "$actual" == "$expected" ]] || die "Update tar $component does not match built file"
done
unsquashfs -ls "$system" > "$work/system.list"
for name in hciattach_opi-x96 wcnmodem.bin wifi_2355b001_1ant.ini bt_configure_pskey.ini bt_configure_rf.ini \
    x96mate-setup.service x96mate-wifi.service x96mate-bluetooth.service x96mate-wireless.timer 90-x96mate.conf; do
    grep -F "/$name" "$work/system.list" >/dev/null || die "SYSTEM missing $name"
done
for name in sprdwl_ng sprdbt_tty uwe5622_bsp_sdio; do
    module=$(grep -E "/extra/x96-mate/$name[.]ko$" "$work/system.list" | sed 's|^squashfs-root/||')
    [[ -n "$module" && "$module" != *$'\n'* ]] || die "Expected exactly one $name.ko in SYSTEM"
    unsquashfs -cat "$system" "$module" > "$work/$name.ko"
    release=${module#*/modules/}; release=${release%%/*}
    [[ $(modinfo -F vermagic "$work/$name.ko" | cut -d ' ' -f 1) == "$release" ]] || die "Kernel vermagic mismatch for $name"
done
for name in x96mate-wifi.service x96mate-wireless.timer; do
    grep -E "/(multi-user|timers)[.]target[.]wants/$name$" "$work/system.list" >/dev/null || die "Missing enabled unit $name"
done
dtb=usr/share/bootloader/sun50i-h616-x96-mate.dtb
unsquashfs -cat "$system" "$dtb" > "$work/x96.dtb"
[[ $(fdtget -t s "$work/x96.dtb" /soc/mmc@4021000 status) == okay ]] || die 'SDIO disabled in DTB'
[[ $(fdtget -t s "$work/x96.dtb" /soc/ir@7040000 linux,rc-map-name) == rc-x96max ]] || die 'IR keymap missing in DTB'
kodi=$(sed -n 's|^squashfs-root/\(.*\/kodi-config\)$|\1|p' "$work/system.list")
[[ -n "$kodi" && "$kodi" != *$'\n'* ]] || die 'Could not identify kodi-config in SYSTEM'
unsquashfs -cat "$system" "$kodi" > "$work/kodi-config"
grep -Fq 'X96 Mate default audio settings' "$work/kodi-config" || die 'HDMI default configuration missing'
grep -Fq 'ALSA:hdmi:CARD=sunxihdmi,DEV=0' "$work/kodi-config" || die 'HDMI output setting missing'
echo "Image checks passed: $img"
if [[ "$publish" == 0 ]]; then
    echo 'PUBLISH=0: build only. Nothing uploaded to GitHub.'
    exit 0
fi

# Publish source first, then an immutable dated tag and a draft release.
# All new release assets must upload before it is made public.
tag="x96-$(date -u +%Y%m%d-%H%M%S)-${commit:0:8}"
git push x96 "HEAD:refs/heads/$branch"
git tag -a "$tag" -m "X96 Mate monthly build $tag" "$commit"
git push x96 "refs/tags/$tag"
gh release create "$tag" --repo "$repo" --verify-tag --draft --prerelease \
    --title "X96 Mate LibreELEC $tag" \
    --notes "Automated development build of source commit $commit. Build-time checks passed; hardware testing is not automatic. Use a separate SD card or keep a backup." \
    "$img" "$img.sha256" "$tarfile" "$tarfile.sha256"
gh release edit "$tag" --repo "$repo" --draft=false --prerelease

# Update index only after the release is available. The 'main' README stays intact.
# Missing releases.json is allowed; any other API failure stops publication.
api="repos/$repo/contents/releases.json"
sha=$(gh api "repos/$repo/contents?ref=main" --jq '.[] | select(.name=="releases.json") | .sha')
if [[ -n "$sha" ]]; then
    gh api "$api?ref=main" --jq .content | base64 -d > "$work/previous.json"
else
    printf '{}\n' > "$work/previous.json"
fi
python3 - "$work" "$repo" "$tag" "$tarfile" "$img" <<'PY'
from pathlib import Path
import sys, json, hashlib, datetime
work, repo, tag, tar, img = sys.argv[1:]
work = Path(work)
name = "LibreELEC-X96-Mate-13.0"
def info(filename):
    p = Path(filename)
    with p.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    return {
        "name": p.name,
        "sha256": digest,
        "size": str(p.stat().st_size),
        "subpath": tag,
        "timestamp": datetime.datetime.fromtimestamp(p.stat().st_mtime, datetime.timezone.utc).strftime("%Y-%m-%d %H:%M:%S"),
    }
old = json.loads((work / "previous.json").read_text())
previous = old.get(name, {}).get("project", {}).get("H616.aarch64", {}).get("releases", {})
entries = [previous[k] for k in sorted(previous, key=int)]
entries = [e for e in entries if e.get("file", {}).get("subpath") != tag]
entries.append({"file": info(tar), "image": info(img)})
old[name] = {
    "canary": 0,
    "prettyname_regex": r"^LibreELEC-H616\.aarch64-(.+?)-x96-mate(?:\.tar|\.img\.gz)$",
    "project": {"H616.aarch64": {
        "displayName": "X96 Mate (H616)",
        "releases": {str(i): e for i, e in enumerate(entries[-6:])},
    }},
    "url": f"https://github.com/{repo}/releases/download/",
}
(work / "releases.json").write_text(json.dumps(old, indent=2) + "\n")
PY
args=(-f "message=Update X96 Mate channel: $tag" -f "branch=main" -f "content=$(base64 -w0 "$work/releases.json")")
if [[ -n "$sha" ]]; then args+=(-f "sha=$sha"); fi
gh api --method PUT "$api" "${args[@]}" --jq '.content.html_url'
echo "Published release: https://github.com/$repo/releases/tag/$tag"
echo "Custom Channel: https://raw.githubusercontent.com/$repo/main/releases.json"
