#!/bin/bash
# Build the iOS 16.7.16 root image (HFS+ for the OnePlus 3 userdata partition)
# on a GitHub Actions macOS runner, straight from Apple's iPhone 8 IPSW.
# Runs as root (owners on the HFS+ image must be kept):
#
#   sudo -E bash tools/ci-mkrootfs.sh WORKDIR
#
# Outputs in WORKDIR/out:
#   ios16-root.img.gz.000..  gzip of the raw 16 GiB HFS+ volume, split into parts
#   d20ap.adt                iPhone 8 device tree, for tools/mkadt.py (--oneplus3)
#
# IPSW: iPhone_4.7_P3_16.7.16_20H392_Restore.ipsw. From its BuildManifest
# (BuildIdentities where Info.DeviceClass == d20ap):
#   OS                   087-86684-044.dmg  (root filesystem, UDIF)
#   Cryptex1,SystemOS    087-86580-047.dmg  (raw APFS)
#   Cryptex1,AppOS       087-86715-047.dmg  (raw APFS)
#   DeviceTree.d20ap.im4p Firmware/all_flash/DeviceTree.d20ap.im4p
set -euo pipefail

W=${1:?usage: ci-mkrootfs.sh WORKDIR}
REPO=$(cd "$(dirname "$0")/.." && pwd)
URL="https://updates.cdn-apple.com/2025FallFCS/fullrestores/122-77002/0281BFC6-38ED-485A-A8BE-8871861174B1/iPhone_4.7_P3_16.7.16_20H392_Restore.ipsw"

mkdir -p "$W/ipsw" "$W/out"
echo "== $(date -u +%H:%M:%S) start; disk:"
df -h /

fetch() {	# fetch PATTERN
	echo "== fetch $1"
	python3 -u "$REPO/tools/remotezip.py" "$URL" "$1" "$W/ipsw" | grep -E 'CRC-32 ok|already' || true
}
fetch "087-86684-044.dmg"	# OS
fetch "087-86580-047.dmg"	# SystemOS cryptex
fetch "087-86715-047.dmg"	# AppOS cryptex
fetch "DeviceTree.d20ap.im4p"
ls -la "$W/ipsw"

OS=$W/ipsw/087-86684-044.dmg
SYSOS=$W/ipsw/087-86580-047.dmg
APPOS=$W/ipsw/087-86715-047.dmg
mv "$OS" "$W/os.dmg"
mv "$SYSOS" "$W/sysos.dmg"
mv "$APPOS" "$W/appos.dmg"

echo "== $(date -u +%H:%M:%S) device tree"
python3 "$REPO/tools/adt.py" unwrap \
	"$W/ipsw/Firmware/all_flash/DeviceTree.d20ap.im4p" "$W/out/d20ap.adt"
ls -la "$W/out/d20ap.adt"

echo "== $(date -u +%H:%M:%S) mkiosroot-mac.sh"
bash "$REPO/tools/mkiosroot-mac.sh" "$W/os.dmg" "$W/sysos.dmg" "$W/appos.dmg" \
	"$W/out/ios16-root.img" 16g

# The DMGs are no longer needed; free them before touching the image again.
rm -rf "$W/os.dmg" "$W/sysos.dmg" "$W/appos.dmg" "$W/ipsw"
df -h /

echo "== $(date -u +%H:%M:%S) mount root read-write"
mkdir -p "$W/root"
DEV=$(hdiutil attach -nobrowse -owners on -imagekey diskimage-class=CRawDiskImage \
	-mountpoint "$W/root" "$W/out/ios16-root.img" | awk 'NR==1{print $1}')
R=$W/root
trap 'hdiutil detach -quiet "$DEV" 2>/dev/null || true' EXIT

echo "--- before tweaks:"
ls "$R" | head -30
ls "$R/Applications" 2>/dev/null | head -10 || true
ls "$R/private/var/staged_system_apps" 2>/dev/null | head -10 || true

# Stock apps: iOS's own first-boot install from staged_system_apps fails on
# code signing here, so move them into /Applications (README step).
if [ -d "$R/private/var/staged_system_apps" ]; then
	mkdir -p "$R/Applications"
	chown 0:0 "$R/Applications"
	chmod 0755 "$R/Applications"
	n=0
	for a in "$R/private/var/staged_system_apps"/*.app; do
		[ -e "$a" ] || continue
		t="$R/Applications/${a##*/}"
		if [ -e "$t" ] || [ -L "$t" ]; then rm -rf "$t"; fi
		mv "$a" "$t"
		n=$((n + 1))
	done
	rmdir "$R/private/var/staged_system_apps" 2>/dev/null || true
	echo "moved $n staged apps to /Applications"
	ls "$R/Applications" | head -10
else
	echo "no staged_system_apps in this image"
fi

# Stock layered wallpapers: HEIC layers need the A11 HEVC decoder; make PNG
# twins and point the .caml files at them.
if [ -d "$R/Library/Wallpaper/Collections" ]; then
	bash "$REPO/tools/wallpaper-heic2png.sh" "$R" | tail -3
else
	echo "no /Library/Wallpaper/Collections in this image"
fi

echo "--- after tweaks:"
ls -la "$R/sbin/launchd" "$R/System/Library/xpc/launchd.plist"
ls "$R/System/Library/Caches/com.apple.dyld" | head -5
du -sh "$R" 2>/dev/null | tail -1
df -h /
sync
hdiutil detach -quiet "$DEV"
trap - EXIT

echo "== $(date -u +%H:%M:%S) fsck"
DEV=$(hdiutil attach -nobrowse -nomount -imagekey diskimage-class=CRawDiskImage "$W/out/ios16-root.img" | awk 'NR==1{print $1}')
fsck_hfs -fn "$DEV" | tail -5
hdiutil detach -quiet "$DEV"

echo "== $(date -u +%H:%M:%S) gzip + split"
cd "$W/out"
rm -f ios16-root.img.gz.part-*
gzip -1 -c ios16-root.img > ios16-root.img.gz
stat -f '%z bytes gz' ios16-root.img.gz
split -b 1500m -a 3 ios16-root.img.gz ios16-root.img.gz.part-
rm -f ios16-root.img ios16-root.img.gz
sha256sum ios16-root.img.gz.part-* d20ap.adt > "$W/SHA256SUMS"
cat "$W/SHA256SUMS"
ls -la "$W/out"
echo "== $(date -u +%H:%M:%S) DONE"
