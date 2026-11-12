#!/usr/bin/env bash
# Secure Boot setup for the Yoga Book 9i (hostname yoga-linux): rEFInd on the Windows
# ESP boots the CachyOS kernels from the btrfs root directly; everything in the chain is
# signed with the "Locally-generated rEFInd key" (refind_local), trusted through shim's MOK.
# Full explanation, order of steps and recovery: docs/yoga-book/secureboot.md
#
#   sudo yoga/secureboot/setup.sh --dry-run     show what would happen, change nothing
#   sudo yoga/secureboot/setup.sh               do it (idempotent; run again any time)
#   sudo yoga/secureboot/setup.sh --revert      undo the ESP/hook/DKMS changes (keys stay)
#
# Options
#   --dry-run          change nothing (the Windows ESP is only mounted read-only)
#   --key-src DIR      where refind_local.key/.crt are if /etc/refind.d/keys has none yet
#                      (default: look on the mounted Windows drive, then mount it read-only)
#   --hide-grub        hide the rEFInd menu entry for the GRUB on the CachyOS ESP (do this
#                      once Secure Boot is on: that GRUB is unsigned and cannot start then)
#   --hide-ubuntu      hide the stale \EFI\ubuntu entry on the Windows ESP in the rEFInd menu
#                      (only hides it: nothing is deleted; the firmware entry stays too)
#   --dkms-own-key     keep DKMS' own key (/var/lib/dkms/mok.*) instead of refind_local;
#                      you then must also `mokutil --import /var/lib/dkms/mok.pub`
#   --allow-other-cert accept a key/cert whose fingerprint is not EXPECT_CERT_SHA1 below (default:
#                      refuse: signing with a key that is not the enrolled one = "Access Denied" at boot)
#   --revert           remove what this script added (hook, DKMS drop-in, rEFInd block/entries);
#                      leaves a marker so ansible does not reinstall them (a normal run removes it)
#
# What it does NOT do, on purpose: toggle Secure Boot, run refind-install, touch the
# firmware boot order or the MOK database, reboot, or write the private key anywhere
# except /etc/refind.d/keys (0600, root).
#
# Everything it changes outside this repo is listed in the summary it prints; the Windows
# ESP files it replaces are first copied to /root/yoga-secureboot-backup/<time>/ (a failed
# backup stops the script before anything on the ESP is modified).
# Exit status: 0 only if the final verification found nothing wrong (see step 6).
set -euo pipefail

# ----- the facts this machine was set up with (verified 2026-11-06 unless noted) -------------
WIN_ESP_PARTUUID=2ea490bf-c083-4b14-8015-87155363e178   # nvme0n1p1, "EFI system partition", holds Windows + rEFInd
GRUB_ESP_PARTUUID=13613d4f-a859-44a1-82e3-f9b8b571c70a  # nvme0n1p6, the CachyOS ESP (GRUB), /boot/efi
WIN_DATA_PARTUUID=9cf64562-dcbf-4b3f-930c-c25a38f92ae7  # nvme0n1p3, Windows-SSD (NTFS), where the old keys were found
EXPECT_CERT_SHA1=01:55:87:57:99:7D:61:4F:61:1E:42:91:F5:2F:E0:30:9D:EA:95:26   # refind_local.crt

# Test hooks (used to try the script as a normal user inside `unshare -Urm` on a scratch tree):
#   SB_DEST=dir  prefix for everything written under /etc and /usr/local     ESP_DIR=dir  use this instead of mounting the ESP
#   SB_TEST=1    skip pacman and dkms     SB_BOOT=dir  instead of /boot     SB_REFIND_SHARE=dir  instead of /usr/share/refind
DEST=${SB_DEST:-}
BOOT=${SB_BOOT:-/boot}
RSHARE=${SB_REFIND_SHARE:-/usr/share/refind}
MODDIR=${SB_MODULES:-/usr/lib/modules}
KEYDIR=$DEST/etc/refind.d/keys
KEY=$KEYDIR/refind_local.key
CRT=$KEYDIR/refind_local.crt
CER=$KEYDIR/refind_local.cer           # DER copy, the form MokManager / mokutil want
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BACKUP_ROOT=${SB_DEST:-}/root/yoga-secureboot-backup
FPF=${CRT%.crt}.sha256                 # SHA256 fingerprint of the cert, read by yoga-sign-kernels
REVERT_MARK=$KEYDIR/.yoga-secureboot-reverted   # left by --revert; ansible skips the hook/DKMS install while it exists
GRUB_DEFAULT_FILE=${SB_GRUB_DEFAULT:-/etc/default/grub}
KEEP_BAK=5                             # refind.conf.bak-* copies kept on the ESP
MARK_BEGIN='# >>> yoga-secureboot (managed by yoga/secureboot/setup.sh, edit there) >>>'
MARK_END='# <<< yoga-secureboot <<<'

DRY=0; ALLOW_OTHER=0; HIDE_GRUB=0; HIDE_UBUNTU=0; DKMS_OWN=0; REVERT=0; KEY_SRC=""
while [ $# -gt 0 ]; do
	case $1 in
		--dry-run) DRY=1 ;;
		--hide-grub) HIDE_GRUB=1 ;;
		--hide-ubuntu) HIDE_UBUNTU=1 ;;
		--dkms-own-key) DKMS_OWN=1 ;;
		--revert) REVERT=1 ;;
		--allow-other-cert) ALLOW_OTHER=1 ;;
		--key-src) KEY_SRC=${2:?--key-src needs a directory}; shift ;;
		-h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d;s/^# \{0,1\}//'; exit 0 ;;
		*) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
	esac
	shift
done

# ----- helpers -------------------------------------------------------------------------------
say()  { printf '\n==> %s\n' "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; WARNINGS+=("$*"); }
FAILS=0   # problems that make the exit status non-zero (failed DKMS rebuilds, bad verification)
fail() { warn "$*"; FAILS=$((FAILS+1)); }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
WARNINGS=()
# run a changing command, or just show it in --dry-run
run() { if [ "$DRY" = 1 ]; then printf '    [dry-run] %s\n' "$*"; else "$@"; fi; }

# Scratch dirs (TMPDIRS) are removed with rm -rf --one-file-system. Mount points (MOUNTS) are
# only ever umount + rmdir'ed, never rm -rf'ed: a failed umount must not delete the ESP's files.
# mktmp/mkmp are NOT called through $(...) (that would register in a subshell and leak);
# they set the global NEWDIR.
TMPDIRS=(); MOUNTS=(); NEWDIR=""
cleanup() {
	local m d
	for m in "${MOUNTS[@]:-}"; do
		[ -n "$m" ] || continue
		if umount "$m" 2>/dev/null; then rmdir "$m" 2>/dev/null || true
		else echo "  ! could not unmount $m: left mounted and NOT removed (umount it by hand)" >&2; fi
	done
	for d in "${TMPDIRS[@]:-}"; do [ -n "$d" ] && rm -rf --one-file-system -- "$d" || true; done
}
trap cleanup EXIT
mktmp() { NEWDIR=$(mktemp -d "${TMPDIR:-/tmp}/yoga-sb.XXXXXX") || die "mktemp failed"; TMPDIRS+=("$NEWDIR"); }
mkmp()  { NEWDIR=$(mktemp -d "${TMPDIR:-/tmp}/yoga-sb-mnt.XXXXXX") || die "mktemp failed"; }   # registered in MOUNTS once mounted

if [ "$(id -u)" != 0 ]; then
	[ "$DRY" = 1 ] || die "run as root (sudo $0 ...). --dry-run works without root but can only look at less."
	warn "not root: --dry-run will skip everything that needs root (mounting the ESP, ...), and it cannot read /etc/refind.d/keys (0700 root): it stops at step 2 unless --key-src DIR is readable. Use sudo for the full dry-run."
fi
IS_ROOT=0; [ "$(id -u)" = 0 ] && IS_ROOT=1

# ----- 0. sanity: right machine, right state -------------------------------------------------
say "0. Checking the machine"
[ "$(hostname)" = yoga-linux ] || die "this is for yoga-linux (hostname is $(hostname))"
[ -d /sys/firmware/efi ] || die "not booted in UEFI mode"
note "Secure Boot right now: $(od -An -tu1 -j4 -N1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | sed 's/ *1/ON/;s/ *0/off/')  (this script never changes it)"
[ "$REVERT" = 1 ] || command -v pacman >/dev/null || die "pacman not found"

# ----- revert --------------------------------------------------------------------------------
revert() {
	local did=removed wdid=restored; [ "$DRY" = 1 ] && { did="would remove"; wdid="would restore"; }
	say "Reverting (keys in $KEYDIR and signed kernels are left alone: harmless)"
	# Check the ESP first: if refind.conf's managed block is damaged the revert stops HERE, with the
	# hook and the DKMS drop-in still in place (removing them first, plus the marker that keeps ansible
	# from reinstalling them, would leave rEFInd booting with Secure Boot on and the next kernel unsigned).
	local conf=""
	if [ "$IS_ROOT" = 1 ]; then
		mount_win_esp
		conf=$ESP/EFI/refind/refind.conf
		if [ -f "$conf" ] && grep -qF "$MARK_BEGIN" "$conf"; then check_conf_markers "$conf"; fi
	fi
	# Back up refind.conf before anything is removed: a failing backup must not leave the hook and drop-in
	# gone, the marker written and the managed block still in place.
	if [ "$IS_ROOT" = 1 ] && [ "$DRY" = 0 ] && [ -f "$conf" ] && grep -qF "$MARK_BEGIN" "$conf"; then
		local rts; rts=$(date +%Y%m%d-%H%M%S)
		cp -a "$conf" "$conf.bak-$rts" || die "backup of refind.conf on the ESP failed; nothing changed"
		prune_bak
	fi
	run rm -f "$DEST/etc/pacman.d/hooks/99-sign-kernel.hook" "$DEST/etc/dkms/framework.conf.d/yoga-secureboot.conf"
	note "$did the pacman hook and the DKMS signing drop-in (rebuild DKMS modules to get DKMS' own key back: dkms autoinstall)"
	if [ -d "$KEYDIR" ] || [ "$DRY" = 1 ]; then
		run install -m 0644 /dev/null "$REVERT_MARK"
		note "$( [ "$DRY" = 1 ] && echo "would leave" || echo left ) the marker $REVERT_MARK: the ansible Secure Boot tasks skip while it exists (a normal run of this script removes it)"
	fi
	if [ "$IS_ROOT" != 1 ]; then warn "not root, cannot touch the ESP (nothing more to show)"; exit 0; fi
	if [ -f "$conf" ] && grep -qF "$MARK_BEGIN" "$conf"; then
		rewrite_conf "$conf"
		note "$did the managed block from refind.conf"
	fi
	run rm -f "$ESP/EFI/refind/yoga-linux.conf"
	# restore the driver this script replaced (oldest backup holds the original), else remove ours
	local first orig=""; first=$(ls -1d "$BACKUP_ROOT"/*/ 2>/dev/null | head -n1 || true)
	[ -n "$first" ] && [ -f "$first/drivers_x64/btrfs_x64.efi" ] && orig=$first/drivers_x64/btrfs_x64.efi
	if [ -n "$orig" ]; then run cp -f "$orig" "$ESP/EFI/refind/drivers_x64/btrfs_x64.efi"; note "$wdid the original btrfs driver from $orig"
	elif [ -f "$ESP/EFI/refind/drivers_x64/btrfs_x64.efi" ]; then
		run rm -f "$ESP/EFI/refind/drivers_x64/btrfs_x64.efi"; note "$did the btrfs driver this script installed"
	fi
	[ "$DRY" = 1 ] || sync
	say "Reverted. Secure Boot must be OFF (it is a firmware setting) for the old GRUB-first boot to work."
	exit 0
}

# ----- Windows ESP mount ---------------------------------------------------------------------
ESP=""
mount_win_esp() {
	[ -n "$ESP" ] && return
	if [ -n "${ESP_DIR:-}" ]; then ESP=$ESP_DIR; note "TEST: using $ESP instead of mounting the ESP"; return; fi
	local dev=/dev/disk/by-partuuid/$WIN_ESP_PARTUUID
	[ -b "$dev" ] || die "Windows ESP $dev not found"
	[ "$(blkid -s TYPE -o value "$dev")" = vfat ] || die "$dev is not vfat"
	local mp; mkmp; mp=$NEWDIR
	local opts=rw; [ "$DRY" = 1 ] && opts=ro
	if command -v fsck.fat >/dev/null; then
		fsck.fat -n "$dev" >/dev/null 2>&1 || warn "fsck.fat -n reports problems on the Windows ESP (a Windows hibernate / fast-startup can leave it dirty). Boot Windows, fully shut down (shutdown /s /t 0), and run this again if the mount below misbehaves."
	fi
	mount -t vfat -o "$opts,shortname=winnt,umask=0077" "$dev" "$mp" || { rmdir "$mp" 2>/dev/null || true; die "cannot mount the Windows ESP"; }
	MOUNTS+=("$mp"); ESP=$mp
	[ -f "$ESP/EFI/Microsoft/Boot/bootmgfw.efi" ] || die "$dev has no EFI/Microsoft/Boot/bootmgfw.efi: not the Windows ESP, refusing"
	[ -d "$ESP/EFI/refind" ] || die "$dev has no EFI/refind: rEFInd is not installed there, refusing"
	note "Windows ESP mounted ($opts) at $ESP, $(df -k --output=avail "$ESP" | tail -n1 | tr -d ' ') KiB free"
}

# check_conf_markers FILE: dies when FILE has the begin marker but no end marker. Here-strings, not
# `printf | grep -q`: grep -q exits at the first match and printf would die of SIGPIPE (141) under
# pipefail on a large file, giving a false "no end marker".
check_conf_markers() {
	local plain; plain=$(tr -d '\r' < "$1")
	if grep -qFx -- "$MARK_BEGIN" <<<"$plain"; then
		grep -qFx -- "$MARK_END" <<<"$plain" || die "$1 has the yoga-secureboot begin marker but no end marker: fix it by hand (remove the half block), then re-run"
	fi
}
# keep only the newest $KEEP_BAK refind.conf.bak-* on the ESP (the full set of install-time backups is in $BACKUP_ROOT)
prune_bak() {
	local old
	for old in $(ls -1 "$ESP"/EFI/refind/refind.conf.bak-* 2>/dev/null | sort | head -n "-$KEEP_BAK"); do rm -f -- "$old"; done
}

# rewrite_conf FILE [BLOCKFILE]: drop the managed block from FILE and, if BLOCKFILE is given, append
# it at the end. Written to a temp file on the same filesystem and renamed over FILE, so a crash
# never leaves a half-written refind.conf. CRLF line endings are preserved. Refuses (dies) when
# the begin marker has no end marker, since the block's extent would be a guess.
rewrite_conf() {
	local f=$1 blk=${2:-} t crlf=0
	local plain; plain=$(tr -d '\r' < "$f")
	check_conf_markers "$f"
	grep -q $'\r' "$f" && crlf=1
	[ "$DRY" = 1 ] && return 0
	t=$(mktemp "$f.new.XXXXXX") || die "cannot create a temp file next to $f"
	{
		awk -v b="$MARK_BEGIN" -v e="$MARK_END" \
			'$0==b{skip=1} !skip{out[++n]=$0} $0==e{skip=0} END{while(n>0&&out[n]=="")n--; for(i=1;i<=n;i++)print out[i]}' <<<"$plain"
		if [ -n "$blk" ]; then echo; cat "$blk"; fi
	} | { if [ "$crlf" = 1 ]; then sed 's/$/\r/'; else cat; fi; } > "$t" || { rm -f "$t"; die "could not write the new $f"; }
	[ -s "$t" ] || { rm -f "$t"; die "new $f would be empty, not replacing it"; }
	mv -f "$t" "$f"
}

# ----- kernel command line (pure functions, no side effects) ----------------------------------
# One-shot / rescue parameters that must never become permanent boot options.
is_oneshot() {
	case $1 in
		systemd.unit=*|systemd.run=*|systemd.debug*|init=*|single|emergency|rescue|S|s|1|2|3|5|nomodeset|rd.break|rd.break=*|break|break=*|rd.shell|rd.emergency=*|rd.debug|\
		BOOT_IMAGE=*|initrd=*|root=*|rootflags=*|ro|rw) return 0 ;;
	esac
	return 1
}
# grub_cmdline FILE: GRUB_CMDLINE_LINUX + GRUB_CMDLINE_LINUX_DEFAULT as one line. FILE is
# root-owned and ansible-managed; it is parsed in a subshell like grub-mkconfig does.
grub_cmdline() {
	[ -r "$1" ] || return 1
	( set +eu; GRUB_CMDLINE_LINUX=""; GRUB_CMDLINE_LINUX_DEFAULT=""; . "$1" >/dev/null 2>&1
	  printf '%s %s\n' "$GRUB_CMDLINE_LINUX" "$GRUB_CMDLINE_LINUX_DEFAULT" )
}
# compose_opts ROOT_UUID ROOT_SUBVOL GRUBFILE: prints the options line. root=/rootflags come from
# the actual root filesystem, the rest from GRUB's config. Dropped one-shot words go to stderr.
compose_opts() {
	local uuid=$1 sub=$2 gf=$3 gl w out seen=" " words=()
	gl=$(grub_cmdline "$gf") || { echo "cannot read $gf" >&2; return 1; }
	out="root=UUID=$uuid rw"
	[ -n "$sub" ] && out="$out rootflags=subvol=$sub"
	read -ra words <<<"$gl"   # (split on whitespace, no globbing: a * in the options stays a *)
	for w in "${words[@]}"; do
		if is_oneshot "$w"; then echo "dropped parameter from $gf: $w" >&2; continue; fi
		case $seen in *" $w "*) continue ;; esac
		seen="$seen$w "; out="$out $w"
	done
	printf '%s\n' "$out"
}

# dkms_foreign CRT: prints one line for every module file in <kernel>/updates/dkms (of each kernel that
# has an installed DKMS module) whose signature is not made by CRT: unsigned, or signed by another key.
# `modinfo -F sig_key` is the SERIAL NUMBER of the signing certificate (hex, colon separated, e.g.
# 1D:AB:..; checked against a real module here), `openssl x509 -serial` prints the same as SERIAL=HEX:
# both are normalised (no colons, upper case, no leading zeros) before comparing. Prints nothing when it
# cannot tell (no dkms, cert unreadable): callers treat "nothing printed" as fine.
norm_hex() { tr -d ':[:space:]' | tr 'a-f' 'A-F' | sed 's/^0*//'; }
dkms_foreign() {
	local want line k f got seen=" "
	command -v dkms >/dev/null || return 0
	want=$(openssl x509 -in "$1" -noout -serial 2>/dev/null | sed 's/^serial=//' | norm_hex) || return 0
	[ -n "$want" ] || return 0
	while IFS= read -r line; do
		k=$(echo "${line#*/}" | cut -d, -f2 | tr -d ' ')
		[ -n "$k" ] || continue
		case $seen in *" $k "*) continue ;; esac
		seen="$seen$k "
		for f in "$MODDIR/$k"/updates/dkms/*.ko*; do
			[ -f "$f" ] || continue
			got=$(modinfo -F sig_key "$f" 2>/dev/null | norm_hex || true)
			[ "$got" = "$want" ] && continue
			if [ -n "$got" ]; then echo "$f (signed by certificate serial $got)"; else echo "$f (unsigned)"; fi
		done
	done < <(dkms status 2>/dev/null | grep ': installed' || true)
}

[ "$REVERT" = 1 ] && revert

# ----- 1. packages ---------------------------------------------------------------------------
say "1. Packages: sbsigntools (sbsign/sbverify), refind (its btrfs driver + docs ONLY, never refind-install), mokutil"
missing=()
[ -n "${SB_TEST:-}" ] || for p in sbsigntools refind mokutil efibootmgr; do pacman -Qq "$p" >/dev/null 2>&1 || missing+=("$p"); done
if [ "${#missing[@]}" -gt 0 ]; then
	note "missing: ${missing[*]}"
	if [ "$IS_ROOT" = 1 ]; then run pacman -S --needed --noconfirm "${missing[@]}"; else note "[dry-run, not root] pacman -S --needed ${missing[*]}"; fi
else
	note "all installed"
fi
if [ "$DRY" = 1 ] && [ "${#missing[@]}" -gt 0 ]; then
	warn "dry-run: ${missing[*]} not installed, so the signing/verification steps below are only described"
	CAN_SIGN=0
else
	CAN_SIGN=1
fi

# ----- 2. the key pair -----------------------------------------------------------------------
say "2. Signing key pair -> $KEYDIR"
src_key=""; src_crt=""
if [ -r "$KEY" ] && [ -r "$CRT" ] || { [ "$IS_ROOT" = 0 ] && [ -e "$KEY" ]; }; then
	src_key=$KEY; src_crt=$CRT; note "already installed"
else
	cands=()
	[ -n "$KEY_SRC" ] && cands+=("$KEY_SRC")
	for d in /run/media/*/Windows-SSD/Users/*/Downloads/refind-bin-*; do [ -d "$d" ] && cands+=("$d"); done
	if [ "${#cands[@]}" = 0 ] && [ "$IS_ROOT" = 1 ] && [ -b /dev/disk/by-partuuid/$WIN_DATA_PARTUUID ]; then
		mkmp; wm=$NEWDIR
		if mount -o ro /dev/disk/by-partuuid/$WIN_DATA_PARTUUID "$wm" 2>/dev/null; then
			MOUNTS+=("$wm"); for d in "$wm"/Users/*/Downloads/refind-bin-*; do [ -d "$d" ] && cands+=("$d"); done
		else rmdir "$wm" 2>/dev/null || true; fi
	fi
	for d in "${cands[@]:-}"; do
		[ -r "$d/refind_local.key" ] && [ -r "$d/refind_local.crt" ] && { src_key=$d/refind_local.key; src_crt=$d/refind_local.crt; break; }
	done
	[ -n "$src_key" ] || die "refind_local.key / refind_local.crt not found (looked in /etc/refind.d/keys and the Windows drive). Pass --key-src DIR. Without the key nothing can be signed.$([ "$IS_ROOT" = 1 ] || echo " (Not root: /etc/refind.d/keys is 0700 root, so even --dry-run needs sudo to read it.)")"
	note "found them in $(dirname "$src_key")"
fi
if [ -r "$src_key" ] && [ -r "$src_crt" ]; then
	# -passin pass: (empty) makes a passphrase-protected key fail at once instead of prompting
	if ! diff -q <(openssl x509 -in "$src_crt" -noout -pubkey) <(openssl pkey -in "$src_key" -passin pass: -pubout) >/dev/null 2>&1; then
		die "$src_key does not match $src_crt (or the key is passphrase-protected: dkms and this script need it unencrypted)"
	fi
	openssl x509 -in "$src_crt" -noout -checkend $((90*86400)) >/dev/null || warn "the certificate expires within 90 days"
	fp=$(openssl x509 -in "$src_crt" -noout -fingerprint -sha1 | cut -d= -f2)
	note "key matches cert; $(openssl x509 -in "$src_crt" -noout -subject), $(openssl x509 -in "$src_crt" -noout -enddate), SHA1 $fp"
	if [ "$fp" != "$EXPECT_CERT_SHA1" ]; then
		if [ "$ALLOW_OTHER" = 1 ]; then
			warn "certificate fingerprint $fp is not the expected $EXPECT_CERT_SHA1; continuing because of --allow-other-cert. It must be the cert enrolled in MOK (mokutil --test-key), else the next boot is 'Access Denied'."
		else
			die "certificate fingerprint $fp is not the expected $EXPECT_CERT_SHA1 (the key enrolled in MOK). Signing with another key makes the kernels and the btrfs driver 'Access Denied' at the next boot. If you really enrolled this one, pass --allow-other-cert."
		fi
	fi
	fp256=$(openssl x509 -in "$src_crt" -noout -fingerprint -sha256 | cut -d= -f2)
	if [ "$src_key" != "$KEY" ]; then
		run install -d -m 0755 "$DEST/etc/refind.d"
		run install -d -m 0700 "$KEYDIR"
		run install -m 0600 "$src_key" "$KEY"
		run install -m 0644 "$src_crt" "$CRT"
		warn "the key was imported from $(dirname "$src_key"): that copy is still there (the Windows NTFS volume is not encrypted). Move it OFFLINE (encrypted USB / password manager) and delete it from Downloads. See docs/yoga-book/secureboot.md, 'Back up the key pair'."
	fi
	# yoga-sign-kernels (pacman hook) refuses to sign when the cert no longer has this fingerprint
	if [ "$DRY" = 0 ] && [ "$IS_ROOT" = 1 ]; then
		{ printf '%s\n' "$fp256" > "$FPF" && chmod 0644 "$FPF"; } || die "could not write $FPF (yoga-sign-kernels needs it)"
		rm -f "$REVERT_MARK"
	fi
	if [ -r "$CRT" ]; then run sh -c "openssl x509 -in '$CRT' -outform DER -out '$CER' && chmod 0644 '$CER'"; else note "[dry-run] would write the DER copy $CER"; fi
fi
SIGN_KEY=$KEY; SIGN_CRT=$CRT; [ -r "$KEY" ] || { SIGN_KEY=$src_key; SIGN_CRT=$src_crt; }
FP256=${fp256:-}
if [ "$IS_ROOT" = 1 ] && [ -r "$KEY" ]; then
	[ "$(stat -c %a "$KEY")" = 600 ] && [ "$(stat -c %U "$KEY")" = root ] || warn "$KEY is not root:0600"
fi

# ----- 3. install the signing script, hook, DKMS drop-in -------------------------------------
say "3. Kernel signing: /usr/local/sbin/yoga-sign-kernels + pacman hook (runs after mkinitcpio's 90- hook)"
SIGNER=$DEST/usr/local/sbin/yoga-sign-kernels
run install -D -m 0755 "$REPO/yoga-sign-kernels" "$SIGNER"
run install -D -m 0644 "$REPO/99-sign-kernel.hook" "$DEST/etc/pacman.d/hooks/99-sign-kernel.hook"
if [ "$IS_ROOT" = 1 ] && [ "$CAN_SIGN" = 1 ]; then
	say "3b. Signing the kernels now"
	if [ "$DRY" = 1 ]; then SB_KEY=$SIGN_KEY SB_CRT=$SIGN_CRT EXPECT_CERT_SHA256=$FP256 "$REPO/yoga-sign-kernels" --check || true
	else SB_KEY=$SIGN_KEY SB_CRT=$SIGN_CRT EXPECT_CERT_SHA256=$FP256 "$SIGNER" || fail "yoga-sign-kernels failed: at least one kernel is NOT signed"; fi
fi

# ----- 4. kernel modules (DKMS) --------------------------------------------------------------
say "4. DKMS module signing"
if [ "$DKMS_OWN" = 1 ]; then
	note "keeping DKMS' own key; MOK import needed: mokutil --import /var/lib/dkms/mok.pub"
	run rm -f "$DEST/etc/dkms/framework.conf.d/yoga-secureboot.conf"
elif { [ -r "$CRT" ] && [ -r "$KEY" ]; } || [ "$DRY" = 1 ]; then
	DK=$DEST/etc/dkms/framework.conf.d/yoga-secureboot.conf
	dk_changed=0; cmp -s "$REPO/dkms-signing.conf" "$DK" 2>/dev/null || dk_changed=1
	run install -D -m 0644 "$REPO/dkms-signing.conf" "$DK"
	# also rebuild when an installed module is not signed by our certificate: a failed re-sign (the
	# drop-in already matches then) is retried, and a rotated key re-signs
	dk_foreign=""; [ -r "$SIGN_CRT" ] && dk_foreign=$(dkms_foreign "$SIGN_CRT")
	if [ -n "$dk_foreign" ]; then
		dk_changed=1; note "installed DKMS modules not signed by refind_local:"; sed 's/^/        /' <<<"$dk_foreign"
	fi
	if [ "$dk_changed" = 0 ]; then
		note "DKMS drop-in unchanged and the installed modules are signed by refind_local: not rebuilding"
	elif [ "$IS_ROOT" = 1 ] && command -v dkms >/dev/null && [ "$DRY" = 0 ] && [ -z "${SB_TEST:-}" ]; then
		# Rebuild every installed module so it is re-signed with the new key. No `dkms remove`
		# first (same as ansible/yoga.yaml): a failed build must not leave the module uninstalled.
		while IFS= read -r line; do
			m=${line%%/*}; rest=${line#*/}; v=${rest%%,*}; k=$(echo "$rest" | cut -d, -f2 | tr -d ' ')
			note "re-signing $m $v for $k"
			if ! { dkms build --force -m "$m" -v "$v" -k "$k" && dkms install --force -m "$m" -v "$v" -k "$k"; }; then
				fail "DKMS re-sign of $m/$v for $k failed (its previous build is still installed)"
			fi
		done < <(dkms status | grep ': installed' || true)
	else
		note "[dry-run/no dkms] would rebuild installed DKMS modules (lenovo-yb9-kbdock) so they are signed with refind_local"
	fi
else
	warn "DKMS drop-in not installed: $KEY or $CRT unreadable (dkms would generate a new key at those paths)"
fi

# ----- 5. Windows ESP: btrfs driver, rEFInd config ------------------------------------------
say "5. Windows ESP (rEFInd): signed btrfs driver + boot entries"
if [ "$IS_ROOT" = 0 ]; then
	note "[dry-run, not root] would mount PARTUUID $WIN_ESP_PARTUUID, back up refind.conf and drivers_x64/, install a signed btrfs_x64.efi, write EFI/refind/yoga-linux.conf and a managed block in refind.conf"
else
mount_win_esp
[ -f "$ESP/EFI/refind/refind.conf" ] || die "$ESP/EFI/refind/refind.conf missing"
check_conf_markers "$ESP/EFI/refind/refind.conf"   # refuse a half block before anything is changed
TS=$(date +%Y%m%d-%H%M%S); BK=$BACKUP_ROOT/$TS
if [ "$DRY" = 0 ]; then
	# Any failure here is fatal and happens before anything on the ESP is modified.
	install -d -m 0700 "$BK/drivers_x64" || die "cannot create the backup dir $BK"
	cp -a "$ESP/EFI/refind/refind.conf" "$BK/refind.conf" || die "backup of refind.conf to $BK failed; ESP untouched"
	if [ -d "$ESP/EFI/refind/drivers_x64" ]; then
		cp -a "$ESP/EFI/refind/drivers_x64/." "$BK/drivers_x64/" || die "backup of drivers_x64 to $BK failed; ESP untouched"
	fi
	if [ -f "$ESP/EFI/refind/yoga-linux.conf" ]; then
		cp -a "$ESP/EFI/refind/yoga-linux.conf" "$BK/yoga-linux.conf" || die "backup of yoga-linux.conf to $BK failed; ESP untouched"
	fi
	cp -a "$ESP/EFI/refind/refind.conf" "$ESP/EFI/refind/refind.conf.bak-$TS" || die "backup of refind.conf on the ESP failed (full?); ESP untouched"
	(cd "$ESP" && find EFI -maxdepth 3 | sort) > "$BK/esp-listing.txt" || die "cannot write $BK/esp-listing.txt"
	note "backups in $BK (and EFI/refind/refind.conf.bak-$TS on the ESP)"
	prune_bak
fi

# 5a. btrfs driver, signed
SRC_DRV=$RSHARE/drivers_x64/btrfs_x64.efi
DST_DRV=$ESP/EFI/refind/drivers_x64/btrfs_x64.efi
if [ -f "$SRC_DRV" ] && [ "$CAN_SIGN" = 1 ]; then
	mktmp; w=$NEWDIR
	sbsign --key "$SIGN_KEY" --cert "$SIGN_CRT" --output "$w/btrfs_x64.efi" "$SRC_DRV" >"$w/sbsign.log" 2>&1 \
		|| { cat "$w/sbsign.log" >&2; die "sbsign of the btrfs driver failed (key unreadable / passphrase-protected / sbsigntools broken?); ESP not modified further"; }
	sbverify --cert "$SIGN_CRT" "$w/btrfs_x64.efi" >/dev/null 2>&1 || die "signed btrfs driver does not verify"
	if [ -f "$DST_DRV" ] && sbverify --cert "$SIGN_CRT" "$DST_DRV" >/dev/null 2>&1; then
		note "btrfs driver already on the ESP and signed by our key"
	else
		run install -d "$ESP/EFI/refind/drivers_x64"
		run install -m 0755 "$w/btrfs_x64.efi" "$DST_DRV"
		note "installed signed btrfs_x64.efi (refind package $(pacman -Q refind 2>/dev/null | cut -d" " -f2 || true); the rEFInd on the ESP must be the same 0.14.x)"
	fi
else
	warn "cannot sign the btrfs driver ($SRC_DRV or sbsigntools missing)"
fi
# the key as a file MokManager can enroll from disk, only needed should the MOK entry turn out to be missing
run install -D -m 0644 "$CER" "$ESP/EFI/refind/keys/refind_local.cer" 2>/dev/null || true

# 5b. kernel entries. Manual stanzas, NOT refind_linux.conf: rEFInd matches an initramfs to
#     a kernel by the digits in the file name, and "vmlinuz-linux-cachyos" has none, so it can
#     neither find initramfs-linux-cachyos.img nor tell the two kernels' initramfs apart.
root_src=$(findmnt -no SOURCE /)               # /dev/nvme0n1p5[/@]
root_dev=${root_src%%[*}; root_sub=${root_src#*[}; root_sub=${root_sub%]}; root_sub=${root_sub#/}
BTRFS_PARTUUID=""
for l in /dev/disk/by-partuuid/*; do [ "$(readlink -f "$l")" = "$(readlink -f "$root_dev")" ] && BTRFS_PARTUUID=${l##*/}; done
[ -n "$BTRFS_PARTUUID" ] || die "no PARTUUID for $root_dev"
# rEFInd's btrfs driver shows the DEFAULT subvolume as the volume root, same as GRUB does, so the
# kernel path has a "@" prefix when the default is the top level (which is what GRUB's BOOT_IMAGE=/@/boot/... says).
if dsub=$(btrfs subvolume get-default / 2>/dev/null); then
	default_sub=$(echo "$dsub" | sed -n 's/.*path \(.*\)$/\1/p'); default_sub=${default_sub#<FS_TREE>/}
	if [ -z "$default_sub" ]; then PFX=$root_sub                  # default subvolume = top level: rEFInd sees /@/boot
	elif [ "$default_sub" = "$root_sub" ]; then PFX=""            # default subvolume = @: rEFInd sees /boot
	else die "btrfs default subvolume '$default_sub' is neither the top level nor '$root_sub'; set PFX by hand in this script"; fi
else
	bi=$(tr ' ' '\n' < /proc/cmdline | sed -n 's/^BOOT_IMAGE=//p'); bi=${bi//\\//}
	[ -n "$bi" ] || die "cannot read the btrfs default subvolume and /proc/cmdline has no BOOT_IMAGE"
	d=${bi%/vmlinuz-*}; d=${d%/boot}; PFX=${d#/}; default_sub="(from BOOT_IMAGE=$bi)"
fi
BP=${PFX:+\\$PFX}\\boot                                      # \@\boot  (EFI path separators)
LP=${PFX:+/$PFX}/boot                                         # /@/boot
note "btrfs root partition $root_dev (PARTUUID $BTRFS_PARTUUID), / is subvol '${root_sub}', default subvol '${default_sub:-<top level>}' => rEFInd path $LP"
# Options come from fixed sources, NOT /proc/cmdline (a rescue boot or a rEFInd prompt edit would
# become permanent): root= and rootflags= from the mounted root, the rest from /etc/default/grub
# (ansible keeps video=eDP-1:panel_orientation=upside_down there: the top panel is mounted upside
# down). Check that Hyprland does not flip the panel a second time (docs/yoga-book/display.md §5).
root_uuid=$(findmnt -no UUID /)
[ -n "$root_uuid" ] || die "cannot determine the filesystem UUID of /"
OPTS=$(compose_opts "$root_uuid" "$root_sub" "$GRUB_DEFAULT_FILE") || die "cannot compose the kernel options from $GRUB_DEFAULT_FILE"
grep -q ' video=eDP-1:' <<<" $OPTS " || warn "no video=eDP-1:... in the options ($GRUB_DEFAULT_FILE lacks it): the boot console will be upside down (ansible adds it)"
[ -n "$root_sub" ] || warn "root is not in a btrfs subvolume: no rootflags=subvol= written"
note "kernel options: $OPTS"
ucode=""
for u in intel-ucode amd-ucode; do [ -f "$BOOT/$u.img" ] && ucode="$ucode initrd=$BP\\$u.img"; done

mktmp; inc=$NEWDIR/yoga-linux.conf
{
	echo "# Generated by yoga/secureboot/setup.sh, do not edit (re-run the script). Included from refind.conf."
	echo "# Manual stanzas because rEFInd cannot pair these kernels with their initramfs on its own."
	n=0
	for k in "$BOOT"/vmlinuz-*; do
		[ -f "$k" ] || continue
		case $k in *.sbsign.*|*.sbstrip.*) continue ;; esac   # leftover scratch files of an old yoga-sign-kernels
		pb=${k##*/vmlinuz-}
		if [ ! -f "$BOOT/initramfs-$pb.img" ]; then echo "# skipped $pb: no $BOOT/initramfs-$pb.img" >&2; continue; fi
		n=$((n+1))
		echo
		echo "menuentry \"CachyOS ($pb)\" {"
		echo "    icon /EFI/refind/icons/os_arch.png"
		echo "    volume $BTRFS_PARTUUID"
		echo "    loader $LP/vmlinuz-$pb"
		echo "    options \"$OPTS$ucode initrd=$BP\\initramfs-$pb.img\""
		if [ -f "$BOOT/initramfs-$pb-fallback.img" ]; then
			echo "    submenuentry \"Boot with the fallback initramfs\" {"
			echo "        options \"$OPTS$ucode initrd=$BP\\initramfs-$pb-fallback.img\""
			echo "    }"
		fi
		echo "    submenuentry \"Boot to a text console\" {"
		echo "        add_options \"systemd.unit=multi-user.target\""
		echo "    }"
		echo "}"
	done
	[ "$n" -gt 0 ] || { echo "no kernels with an initramfs found in $BOOT" >&2; exit 1; }
} > "$inc" || die "could not generate the kernel entries"
if [ -f "$ESP/EFI/refind/yoga-linux.conf" ]; then
	if cmp -s "$ESP/EFI/refind/yoga-linux.conf" "$inc"; then note "yoga-linux.conf unchanged"
	else note "yoga-linux.conf changes (old -> new; the old one is saved in ${BK:-the backup dir}):"; diff -u "$ESP/EFI/refind/yoga-linux.conf" "$inc" | sed 's/^/        /' || true; fi
else note "yoga-linux.conf is new"; fi
if [ "$DRY" = 0 ]; then
	cp -f "$inc" "$ESP/EFI/refind/yoga-linux.conf.new" && chmod 0644 "$ESP/EFI/refind/yoga-linux.conf.new" && mv -f "$ESP/EFI/refind/yoga-linux.conf.new" "$ESP/EFI/refind/yoga-linux.conf" \
		|| die "could not write $ESP/EFI/refind/yoga-linux.conf"
fi

# 5c. refind.conf: one managed block at the end (replaced on every run)
conf=$ESP/EFI/refind/refind.conf
[ -f "$conf" ] || die "$conf missing"
dont="$BTRFS_PARTUUID:@/boot,$BTRFS_PARTUUID:boot"       # rEFInd's own scan of the btrfs boot dir would add broken (initrd-less) duplicates
[ "$HIDE_GRUB" = 1 ] && dont="$dont,$GRUB_ESP_PARTUUID:EFI/cachyos"
[ "$HIDE_UBUNTU" = 1 ] && dont="$dont,$WIN_ESP_PARTUUID:EFI/ubuntu"
mktmp; blk=$NEWDIR/block
{
	echo "$MARK_BEGIN"
	echo "dont_scan_dirs +,$dont"
	echo "default_selection \"CachyOS (linux-cachyos)\""
	echo "include yoga-linux.conf"
	echo "$MARK_END"
} > "$blk"
rewrite_conf "$conf" "$blk"     # (markers were validated in step 5 already); only writes when not --dry-run
if [ "$DRY" = 1 ]; then
	note "[dry-run] would (re)write this block at the end of EFI/refind/refind.conf:"; sed 's/^/        /' "$blk"
	note "[dry-run] and write EFI/refind/yoga-linux.conf:"; sed 's/^/        /' "$inc"
else
	sync
fi
if grep -nE '^\s*(scan_driver_dirs|scanfor)\b' "$conf" | grep -v '^\s*[0-9]*:\s*#' >/dev/null 2>&1; then
	warn "refind.conf sets scan_driver_dirs/scanfor: check it still loads EFI/refind/drivers_x64 and scans the ESPs"
fi

# ----- 6. verification summary --------------------------------------------------------------
say "6. Verification (sbverify against $SIGN_CRT)"
verify() { # verify FILE CRITICAL(1/0): prints one line; a missing / unsigned / foreign-signed CRITICAL file is recorded with fail() (or warn() in --dry-run); always returns 0
	local f=$1 crit=${2:-1} name why=""
	name=${f#"$ESP"}
	if [ ! -f "$f" ]; then printf '    %-58s MISSING\n' "$name"; why="missing"
	elif sbverify --cert "$SIGN_CRT" "$f" >/dev/null 2>&1; then printf '    %-58s OK signed by refind_local\n' "$name"; return 0
	elif grep -q 'No signature table' <<<"$(sbverify --list "$f" 2>&1)"; then printf '    %-58s UNSIGNED\n' "$name"; why="UNSIGNED"
	else why="signed by another key: $(sbverify --list "$f" 2>&1 | sed -n 's/^ - subject: //p' | head -n1)"; printf '    %-58s %s\n' "$name" "$why"; fi
	[ "$crit" = 1 ] || return 0
	if [ "$DRY" = 1 ]; then warn "dry-run: $name is $why (a real run would have fixed it, or failed)"
	else fail "$name: $why. With Secure Boot ON this does not boot (Access Denied)."; fi
}
if [ "$CAN_SIGN" = 1 ]; then
	for f in "$BOOT"/vmlinuz-*; do
		case $f in *.sbsign.*|*.sbstrip.*) warn "leftover scratch file $f (old yoga-sign-kernels): delete it"; continue ;; esac
		verify "$f" 1
	done
	verify "$DST_DRV" 1
	verify "$ESP/EFI/refind/grubx64.efi" 1       # shim loads this: it is rEFInd
	verify "$ESP/EFI/refind/refind_x64.efi" 0
	if [ -f "$ESP/EFI/refind/shimx64.efi" ]; then
		if sbverify --cert "$RSHARE/keys/microsoft-uefica-public.crt" "$ESP/EFI/refind/shimx64.efi" >/dev/null 2>&1; then
			printf '    %-58s OK signed by Microsoft UEFI CA 2011 (firmware db has it)\n' /EFI/refind/shimx64.efi
		else printf '    %-58s NOT verifiable against the Microsoft UEFI CA 2011 (2023-CA-only shim, or damaged): check by hand\n' /EFI/refind/shimx64.efi; fi
	fi
fi
for m in $(dkms status 2>/dev/null | sed -n 's|^\([^/]*\)/.*: installed.*|\1|p' | sort -u); do
	printf '    DKMS %-30s signer: %s\n' "$m" "$(modinfo -F signer "$(echo "$m" | tr - _)" 2>/dev/null || echo '(not loadable by name, check by hand)')"
done
if [ "$DKMS_OWN" = 0 ] && [ -r "$SIGN_CRT" ]; then
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		if [ "$DRY" = 1 ]; then warn "dry-run: DKMS module not signed by refind_local: $line (a real run would rebuild it)"
		else fail "DKMS module not signed by refind_local: $line. Secure Boot ON refuses to load it (the keyboard dock driver)."; fi
	done < <(dkms_foreign "$SIGN_CRT")
fi
if [ "$DRY" = 0 ]; then
	echo; echo "    EFI/refind/refind.conf, managed block:"
	awk -v b="$MARK_BEGIN" -v e="$MARK_END" '$0==b{p=1} p{print "        " $0} $0==e{p=0}' "$conf"
fi
fi   # IS_ROOT

# ----- 7. what is left for a human -----------------------------------------------------------
# The firmware entry for rEFInd-via-shim: found by its device path (Windows ESP PARTUUID +
# \EFI\refind\shimx64.efi), not by a hard-coded Boot0005.
efi_v=$(efibootmgr -v 2>/dev/null || true)
entry=$(printf '%s\n' "$efi_v" | awk -v u="$WIN_ESP_PARTUUID" '/^Boot[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]/ && tolower($0) ~ tolower(u) && tolower($0) ~ /efi.refind.shimx64\.efi/ {print substr($1,5,4); exit}')
bo=$(printf '%s\n' "$efi_v" | sed -n 's/^BootOrder: //p')
if [ -n "$entry" ]; then
	rest=$(printf '%s\n' "$bo" | tr ',' '\n' | grep -vix "$entry" | grep . | paste -sd, || true)
	neworder="$entry${rest:+,$rest}"
	order_line="         sudo efibootmgr -o $neworder      # rEFInd via shim = Boot$entry"
	cur_first=${bo%%,*}
	[ "${cur_first^^}" = "${entry^^}" ] && order_line="         (already first in BootOrder: Boot$entry, rEFInd via shim)"
else
	order_line="         no firmware entry for \\EFI\\refind\\shimx64.efi on PARTUUID $WIN_ESP_PARTUUID found in 'efibootmgr -v':
         create it (check disk/partition first): sudo efibootmgr -c -d /dev/nvme0n1 -p 1 -L rEFInd -l '\\EFI\\refind\\shimx64.efi'"
fi
say "7. Left for you (docs/yoga-book/secureboot.md has the reasoning)"
cat <<EOF
  Secure Boot is already ON on this machine; the chain is shim -> rEFInd -> signed kernel.
  1. MOK: check that refind_local.cer is enrolled:
         mokutil --test-key /etc/refind.d/keys/refind_local.cer      # "is already enrolled"
     If not: sudo mokutil --import /etc/refind.d/keys/refind_local.cer  (one-time password, MokManager at next boot)
  2. Boot order (rEFInd via shim first, GRUB/Windows after):
$order_line
  3. Before every reboot: sudo /usr/local/sbin/yoga-sign-kernels --check
     Re-run this script after adding a kernel package or changing GRUB_CMDLINE_LINUX* in /etc/default/grub
     (the rEFInd entries and options are generated from them, not read live).
  4. After rebooting: mokutil --sb-state (enabled); cat /proc/cmdline (has initrd=..., no BOOT_IMAGE=/@/boot);
     modinfo -F signer lenovo_yb9_kbdock; the keyboard dock still works.
  5. Optional: hide the dead (unsigned) GRUB entry in the rEFInd menu: sudo $0 --hide-grub
  Way back at any point: firmware setup -> Secure Boot OFF, then pick the GRUB entry (F12 menu "cachyos"),
  or Windows (have the BitLocker recovery key at hand if Windows uses it). Undo the files: sudo $0 --revert
EOF
if [ "${#WARNINGS[@]}" -gt 0 ]; then say "Warnings"; printf '  ! %s\n' "${WARNINGS[@]}"; fi
[ "$DRY" = 1 ] && say "dry-run: nothing was changed."
if [ "$FAILS" -gt 0 ]; then
	printf '\n!!!! %d PROBLEM(S) above (see the warnings): do NOT reboot with Secure Boot ON until fixed !!!!\n' "$FAILS" >&2
	exit 1
fi
exit 0
