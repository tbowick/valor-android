#!/usr/bin/env bash
# Step 3 of 3 for the Valor release signing key: ENCRYPTED OFF-MACHINE COPY
# and RESTORE TEST (R2). Both local copies are in the same machine, so a
# theft, fire or dead PSU loses both; this copy goes on a USB stick that is
# then stored somewhere else. The USB disk is vfat (no file permissions), so
# the encryption carries all the protection.
#
#   OFFSITE_DIR=/media/... scripts/05c-offsite-backup.sh
#       OFFSITE_DIR must be on a removable/USB disk (RM=1, HOTPLUG=1 or
#       TRAN=usb) that is not $HOME's disk and not BACKUP_DIR's disk (K2). The
#       script prints the disk's model and serial and asks you to confirm it.
#       Encrypts ~/.valor-signing (keystore, cert, fingerprint, lineage if any,
#       plus a SHA-256 manifest) with gpg --symmetric (AES-256; gpg reads the
#       passphrase on this terminal, never through a desktop pinentry that
#       offers to save it, K12), and writes the archive, its .sha256 and a
#       plaintext README-restore (no secrets, K18) to $OFFSITE_DIR.
#   scripts/05c-offsite-backup.sh --restore-test FILE.tar.gpg
#       REQUIRED after writing (K3): unmount the stick, unplug it, plug it back
#       in (ideally into another machine), then run this. It checks the
#       archive's .sha256, decrypts into a private temp dir in /dev/shm (RAM),
#       checks the manifest, compares the certificate fingerprint with the
#       recorded one, proves the private key works with `keytool -certreq`
#       (asks for the keystore password), then shreds everything.
#
# Paste the gpg passphrase and the keystore password from your password
# manager; don't type them from memory. the maintainer runs this himself. It never takes
# a password or passphrase. Run it in a plain terminal: no `script`, no
# asciinema, no tmux pipe-pane or other input logging (K20).
set -euo pipefail
# shellcheck source=scripts/keys-common.sh
source "$(dirname "$0")/keys-common.sh"

require_interactive
find_keytool
check_key_dir
command -v gpg >/dev/null || die "gpg not found"
umask 077

GPG_OPTS=(--pinentry-mode loopback --no-symkey-cache)

restore_test() {
  local archive="$1" tmp fpr_in fpr_cert fpr_local
  is_plain_file "$archive" || die "$archive not found or not a regular file"
  archive="$(realpath "$archive")"
  if is_plain_file "$archive.sha256"; then
    (cd "$(dirname "$archive")" && sha256sum --strict -c "$(basename "$archive").sha256") \
      || die "$archive does not match $archive.sha256: the copy on the stick is damaged"
  else
    die "$archive.sha256 not found next to the archive"
  fi
  tmp="$(mktemp -d /dev/shm/valor-restore.XXXXXX)"
  _CLEAN_DIRS+=("$tmp")
  chmod 700 "$tmp"
  cd "$tmp"   # K7
  echo "Restore test: decrypting $archive into $tmp."
  echo "Paste the gpg passphrase from your password manager:"
  gpg --quiet "${GPG_OPTS[@]}" --decrypt "$archive" | tar -C "$tmp" -xf -
  for f in valor-release.p12 valor-release-cert.pem valor-release-cert.sha256 MANIFEST.sha256; do
    is_plain_file "$tmp/$f" || die "the archive has no $f"
  done
  (cd "$tmp" && sha256sum --strict --quiet -c MANIFEST.sha256) || die "restored files do not match the archive's manifest"
  echo "restored files match the manifest"
  fpr_cert="$(cert_fingerprint "$tmp/valor-release-cert.pem")"
  fpr_in="$(read_fpr "$tmp/valor-release-cert.sha256")"
  [ "$fpr_cert" = "$fpr_in" ] || die "restored certificate ($fpr_cert) does not match the restored fingerprint file ($fpr_in)"
  if path_taken "$FPR_FILE"; then
    fpr_local="$(read_fpr "$FPR_FILE")"
    [ "$fpr_cert" = "$fpr_local" ] || die "restored certificate ($fpr_cert) does not match $FPR_FILE ($fpr_local)"
    echo "restored certificate matches $FPR_FILE"
  fi
  if is_plain_file "$KEYSTORE"; then
    cmp "$tmp/valor-release.p12" "$KEYSTORE" || die "restored keystore differs from $KEYSTORE"
    echo "restored keystore is byte-identical to $KEYSTORE"
  fi
  # Use the private key: -certreq signs a request with it. Output stays in
  # the RAM temp dir and is shredded on exit.
  echo "Proving the restored private key works (keytool -certreq). Paste the keystore password:"
  "$KEYTOOL" -certreq -alias "$ALIAS" -keystore "$tmp/valor-release.p12" -storetype PKCS12 \
    -file "$tmp/check.csr" || die "keytool could not use the restored private key"
  is_plain_file "$tmp/check.csr" || die "keytool wrote no certificate request"
  if is_plain_file "$BACKUP_NOTE"; then
    echo "restore_test_passed=$(date -Is) $archive" >> "$BACKUP_NOTE"
  fi
  echo "restored certificate fingerprint: $fpr_cert"
  echo "RESTORE TEST OK (temporary copy is shredded on exit)"
}

if [ "${1:-}" = "--restore-test" ]; then
  [ -n "${2:-}" ] || die "usage: $0 --restore-test FILE.tar.gpg"
  restore_test "$2"
  exit 0
fi
[ -z "${1:-}" ] || die "usage: OFFSITE_DIR=... $0   or   $0 --restore-test FILE.tar.gpg"

for f in "$KEYSTORE" "$CERT" "$FPR_FILE"; do
  is_plain_file "$f" || die "$f is missing; run 05a and 05b first"
done
backup_disk="$(note_get backup_disk)"
[ -n "$backup_disk" ] || die "no backup recorded in $BACKUP_NOTE; run 05b first"

# K1/K4/K5 (real disk, not vault/repo, not $HOME's or KEY_DIR's disk), then K2.
require_separate_disk OFFSITE_DIR "${OFFSITE_DIR:-}"
[ "$TARGET_DISK" != "$backup_disk" ] \
  || die "OFFSITE_DIR ($OFFSITE_DIR) is on the same disk as BACKUP_DIR ($backup_disk); use the USB stick"
rm_="$(lsblk_field "$TARGET_DISK" RM)"; hp_="$(lsblk_field "$TARGET_DISK" HOTPLUG)"; tran_="$(lsblk_field "$TARGET_DISK" TRAN)"
{ [ "$rm_" = 1 ] || [ "$hp_" = 1 ] || [ "$tran_" = usb ]; } \
  || die "OFFSITE_DIR ($OFFSITE_DIR) is on $TARGET_DISK, which is not removable (RM=$rm_ HOTPLUG=$hp_ TRAN=$tran_); use the USB stick"
desc="$(disk_desc "$TARGET_DISK")"
echo
echo "The off-site copy goes to $TARGET_DISK: $desc"
read -r -p "Is this the USB stick you will store away from this machine? Type yes: " answer
[ "$answer" = yes ] || die "not confirmed; nothing written"

fpr="$(read_fpr "$FPR_FILE")"
files=(valor-release.p12 valor-release-cert.pem valor-release-cert.sha256)
if path_taken "$LINEAGE"; then files+=(valor-release.lineage); fi
fpr8="$(printf '%s' "$fpr" | tr -d ':' | cut -c1-8)"
base="valor-signing-$fpr8-$(date +%Y%m%d)"
out="$OFFSITE_DIR/$base.tar.gpg"
readme="$OFFSITE_DIR/README-restore-$base.txt"
for p in "$out" "$out.sha256" "$out.partial" "$readme"; do
  path_taken "$p" && die "$p already exists; refusing to overwrite (K17)"
done
mkdir -p "$OFFSITE_DIR"

# The manifest lets the restore test check every restored file (K3).
man="$(mktemp -d /dev/shm/valor-manifest.XXXXXX)"
_CLEAN_DIRS+=("$man")
(cd "$KEY_DIR" && sha256sum "${files[@]}") > "$man/MANIFEST.sha256"
cd "$man"   # K7

echo "Writing $out."
echo "gpg asks for a NEW passphrase on this terminal: generate a long random one (20+ characters)"
echo "in your password manager and paste it. Don't let any dialog save it."
_CLEAN_FILES+=("$out.partial")
tar -C "$KEY_DIR" -cf - "${files[@]}" -C "$man" MANIFEST.sha256 \
  | gpg "${GPG_OPTS[@]}" --symmetric --cipher-algo AES256 \
      --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65011712 \
      --output "$out.partial"
sync -f "$out.partial"
mv -n "$out.partial" "$out"
path_taken "$out.partial" && die "$out appeared while writing; refusing to overwrite it"
(set -o noclobber; cd "$OFFSITE_DIR" && sha256sum "$base.tar.gpg" > "$base.tar.gpg.sha256")

(set -o noclobber; cat > "$readme" <<README
Valor Browser release signing key: encrypted backup (no secrets in this file)

Archive: $base.tar.gpg
Expected certificate SHA-256 fingerprint:
  $fpr

To restore without the Valor repo (on any Linux machine with gpg and a JDK 17+):
  sha256sum -c $base.tar.gpg.sha256
  mkdir -m 700 /dev/shm/valor-restore && cd /dev/shm/valor-restore
  gpg --pinentry-mode loopback --decrypt /path/to/$base.tar.gpg | tar -xf -
  sha256sum -c MANIFEST.sha256
  openssl x509 -in valor-release-cert.pem -noout -fingerprint -sha256   # must match the line above
  keytool -list -v -keystore valor-release.p12 -storetype PKCS12 -alias valor
Paste the gpg passphrase and the keystore password from the password manager.
Keep the restored files in RAM (/dev/shm); shred them when done:
  find /dev/shm/valor-restore -type f -exec shred -u {} + && rm -rf /dev/shm/valor-restore
README
)
sync -f "$out"
{
  echo "offsite_archive=$base.tar.gpg"
  echo "offsite_disk=$TARGET_DISK"
  echo "offsite_disk_desc=$desc"
  echo "offsite_fs_uuid=$TARGET_UUID"
  echo "offsite_written=$(date -Is)"
} >> "$BACKUP_NOTE"

echo "wrote $out, $out.sha256 and $readme"
echo
echo "NOT DONE YET (K3). The restore test must read the stick, not the page cache:"
echo "  1. unmount the stick and unplug it"
echo "  2. plug it back in (ideally into another machine) and let it mount"
echo "  3. scripts/05c-offsite-backup.sh --restore-test $(printf '%q' "$out")"
echo "     (if the stick mounts somewhere else, use that path; keep the quotes or escapes for spaces)"
echo "     pasting both secrets from the password manager"
echo "Then store the stick away from this machine."
