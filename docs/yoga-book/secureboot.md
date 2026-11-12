# Secure Boot with rEFInd + shim + a local key

## Chain of trust

```
firmware db (Microsoft UEFI CA)  ->  shimx64.efi          on the Windows ESP, \EFI\refind\
shim MOK list (your key)         ->  rEFInd (grubx64.efi) + btrfs_x64.efi driver, signed with the local key
rEFInd                           ->  /boot/vmlinuz-*       on the btrfs root, signed with the local key
kernel                           ->  DKMS modules (lenovo-yb9-kbdock), signed with the same key
```

One key pair (`/etc/refind.d/keys/refind_local.{key,crt}`, "Locally-generated rEFInd key") signs everything, and
its certificate is enrolled in shim's MOK once. The kernel does not lock itself down with Secure Boot on here
(`lockdown` stays `[none]`), so modules are checked by signature but not enforced.

## Why rEFInd and manual entries

GRUB would need a signed GRUB and a signed config story. rEFInd already exists on the Windows ESP, and an
EFI-stub kernel only needs its own signature. rEFInd pairs a kernel with its initramfs by the digits in the file
name; `vmlinuz-linux-cachyos` has none, so autodetection fails. `yoga/secureboot/setup.sh` therefore writes
explicit entries to `\EFI\refind\yoga-linux.conf` (one per `/boot/vmlinuz-*`, with microcode, its own initramfs and
the options from a fixed source: `root=UUID=...`/`rootflags=subvol=...` from the mounted root plus
`GRUB_CMDLINE_LINUX` and `GRUB_CMDLINE_LINUX_DEFAULT` from `/etc/default/grub`, which ansible keeps and which
carries `video=eDP-1:panel_orientation=upside_down`). It does **not** copy `/proc/cmdline`, so a one-off
`systemd.unit=`, `init=` or `nomodeset` from a rescue boot never becomes permanent; such words are dropped with a
message. The file is included from `refind.conf`. **Re-run `setup.sh` after adding a kernel package or changing
the GRUB command line**: the entries are generated, not read live. The `@` in `\@\boot\...` is the btrfs default subvolume.

## Order (everything with Secure Boot OFF; ON last)

```
sudo yoga/secureboot/setup.sh --dry-run        # shows what it would do (needs sudo: the keys are root-only, 0700)
sudo dd if=/dev/disk/by-partuuid/<windows-esp> of=~/win-esp.img bs=1M   # back up the Windows ESP (260 MB)
sudo yoga/secureboot/setup.sh                  # idempotent; installs sbsigntools/refind/mokutil/efibootmgr, signs kernels,
                                               # installs the pacman hook, points DKMS at the key, writes entries
sudo efibootmgr -v                             # find the rEFInd-via-shim entry (File(\EFI\refind\shimx64.efi))
sudo efibootmgr -o 0005,<the others>           # ...and make it first in BootOrder (setup.sh prints the exact command)
reboot; pick "CachyOS (linux-cachyos)"         # still Secure Boot OFF; verify, then
firmware setup -> Secure Boot: Enabled         # (turn on "Allow Microsoft 3rd party UEFI CA" if the BIOS has it)
mokutil --sb-state; mokutil --test-key /etc/refind.d/keys/refind_local.cer
```
If `--test-key` says it isn't enrolled: `sudo mokutil --import /etc/refind.d/keys/refind_local.cer`, set a one-time
password, finish in MokManager at the next boot. Keep the GRUB entry (its way back) and Windows in `BootOrder`.

## After every kernel update

`/etc/pacman.d/hooks/99-sign-kernel.hook` runs `/usr/local/sbin/yoga-sign-kernels`, signing every
`/boot/vmlinuz-*` not signed by your key (atomic rename, mode 0644). **Always check before rebooting:**

```
sudo yoga-sign-kernels --check        # exit 0 = every kernel signed by our key
```
Why: mkinitcpio overwrites `/boot/vmlinuz-*` with an unsigned kernel and keeps no old copy; pacman only warns when
a PostTransaction hook fails; and if `sbsigntools` is missing the hook is skipped (`Depends = sbsigntools`: pacman
does not print an error for that, so you only notice when `--check` fails). Secure Boot ON +
unsigned kernel = "Access Denied" and the only way back is Secure Boot off (or Windows from the F12 menu).
Not covered by signatures: the initramfs and the kernel command line (the usual shim + rEFInd trade-off).

## Back up the key pair

`/etc/refind.d/keys/refind_local.{key,crt}` is the only thing that can sign for the enrolled MOK entry. Keep an
**offline copy** (encrypted USB stick or password manager; never the unencrypted Windows NTFS volume, which is
where the original was found: delete that copy once it is stored elsewhere). Without the key you re-do the MOK
enrollment with a new one and re-sign everything.

Danger: if either file is missing, DKMS silently generates a **new** key + cert at those paths (and overwrites
the one that is left). Everything signed afterwards is signed with a key that is not enrolled, and the next boot
is "Access Denied". Guards: `setup.sh` refuses a cert whose fingerprint is not the expected one (unless
`--allow-other-cert`), writes the SHA256 fingerprint to `refind_local.sha256`, and `yoga-sign-kernels` refuses to
sign or check with a cert that does not match it. Make accidental loss/overwrite harder too:

```
sudo chattr +i /etc/refind.d/keys/refind_local.key /etc/refind.d/keys/refind_local.crt
```
To rotate the key on purpose (safest with Secure Boot **off** in the firmware setup: nothing is verified, so a
mistake cannot make the machine unbootable; turn it back on once the new chain is in place). With Secure Boot on,
keep the old cert enrolled throughout and go in this order:

1. Make the new key and cert somewhere else, then `mokutil --import <new.der>`, reboot and complete the
   MokManager enrolment (the old chain still boots meanwhile). Confirm with `mokutil --test-key <new.der>`
   (or `mokutil --list-enrolled`). If the prompt was missed, nothing has changed yet: import again.
2. Only then `sudo chattr -i` the two key files, replace them, re-run
   `setup.sh --allow-other-cert` (it re-signs the kernels and, because the installed DKMS modules are then not
   signed by the new cert, rebuilds them), put the new cert's SHA1 into `EXPECT_CERT_SHA1` at the top of
   `setup.sh` so later runs need no flag, then `chattr +i` again.
3. Also re-sign rEFInd itself with the new key (`EFI/refind/grubx64.efi` and `refind_x64.efi` on the Windows ESP:
   `sbsign --key ... --cert ...`); otherwise setup.sh's step 6 (verification) reports it as signed by another key and every run exits 1.
4. Reboot into the new chain and check it boots with Secure Boot on. Only after that remove the old cert
   (`mokutil --delete <old.der>`, confirmed in MokManager at the next boot).

## If it will not boot

1. Firmware setup (Novo / Fn+F2), **turn Secure Boot off**: the GRUB entry boots as before.
2. Or boot **Windows Boot Manager** from the F12 menu (Microsoft-signed).
3. From Linux: `sudo yoga/secureboot/setup.sh --revert` (removes hook, DKMS drop-in, rEFInd block and entries,
   restores the previous btrfs driver; keys stay; it leaves `/etc/refind.d/keys/.yoga-secureboot-reverted`, so the
   ansible Secure Boot tasks do not reinstall the hook and DKMS drop-in until a normal `setup.sh` run removes it).
   Backups: `/root/yoga-secureboot-backup/<time>/` and
   `EFI\refind\refind.conf.bak-<time>` on the ESP (newest 5 kept; the old `yoga-linux.conf` is in the backup dir too).
4. Entry fails with Secure Boot **off**: a path problem (initrd/root); edit the options in rEFInd (F2/Insert).
5. With it on: shim "Security Violation" on rEFInd = cert not in MOK; kernel "Access Denied" = unsigned or wrong
   key (`--check`); no btrfs entries = driver unsigned; boots Windows directly = firmware didn't find shim
   (`efibootmgr`); a very old shim can be revoked in `dbx`: replace it with a current Fedora/Ubuntu `shimx64.efi`.

## Windows and BitLocker

Changing the Secure Boot state changes TPM PCR 7, which triggers a BitLocker recovery prompt if Windows uses it.
Have the recovery key, or suspend BitLocker, before toggling. (On the original machine Windows was plain NTFS.)

## Verified

Booted through shim with Secure Boot on; `mokutil --sb-state` enabled; the kernel and the dock module loaded with
no verification failures; `yoga-sign-kernels --check` passed; the pacman hook signed the real 7.3.3 kernel update
(both kernels signed by the local key, checked after it and again before a reboot).
