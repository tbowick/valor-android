#!/usr/bin/env bash
# Step 2 of 3 for the Valor release signing key: BACKUP AND EXPORT.
# Idempotent: rerun it after any failure. Each step is skipped when it is
# already done, and nothing that differs is ever overwritten (R13, K6).
#   - copies the keystore to $BACKUP_DIR: a real disk (not tmpfs, FUSE or a
#     network mount) other than the physical disk $HOME is on (R12, K1, K5)
#   - exports the public certificate (keytool asks for the keystore password)
#   - writes the public SHA-256 fingerprint to ~/.valor-signing/valor-release-cert.sha256
#   - backs up the certificate, the fingerprint and, if present, the v3 rotation
#     lineage file (R14)
#   - records where the backup is in ~/.valor-signing/backup-locations.txt
#     (public: path, filesystem UUID, disk model and serial; no secrets) (K4)
# the maintainer runs this himself in a terminal. It never takes the password.
# Run it in a plain terminal: no `script`, no asciinema, no tmux pipe-pane or
# other input logging (K20).
#
# Usage: BACKUP_DIR=/path/on/another/disk scripts/05b-keygen-backup-export.sh
#   BACKUP_DIR is required and has no default. Choose a directory that isn't
#   indexed, synced or readable by agents, and add it to the agents' deny rules.
set -euo pipefail
# shellcheck source=scripts/keys-common.sh
source "$(dirname "$0")/keys-common.sh"

require_interactive
find_keytool
check_key_dir
require_separate_disk BACKUP_DIR "${BACKUP_DIR:-}"

is_plain_file "$KEYSTORE" || die "$KEYSTORE is missing or not a regular file; run scripts/05a-keygen-generate.sh first"
recorded="$(note_get backup_dir)"
if [ -n "$recorded" ] && [ "$recorded" != "$TARGET_REAL" ]; then
  die "a backup is already recorded at $recorded (in $BACKUP_NOTE); rerun with BACKUP_DIR=$recorded"
fi

umask 077
cd "$KEY_DIR"   # K7: a JVM crash file lands here, not in the repo
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
chmod 600 "$KEYSTORE"

# 1. Keystore backup.
copy_once "$KEYSTORE" "$BACKUP_DIR/valor-release.p12"

# 2. Public certificate.
if path_taken "$CERT"; then
  is_plain_file "$CERT" || die "$CERT exists and is not a regular file; refusing"
  openssl x509 -in "$CERT" -noout >/dev/null 2>&1 || die "$CERT exists but is not a certificate; move it aside and rerun"
  echo "certificate already exported: $CERT"
else
  echo "Exporting the public certificate (keytool asks for the keystore password):"
  "$KEYTOOL" -exportcert -rfc -alias "$ALIAS" -keystore "$KEYSTORE" -storetype PKCS12 -file "$CERT"
  chmod 644 "$CERT"
fi

# 3. Fingerprint file (public data only).
fpr="$(cert_fingerprint "$CERT")"
if path_taken "$FPR_FILE"; then
  [ "$(read_fpr "$FPR_FILE")" = "$fpr" ] || die "$FPR_FILE does not match $CERT; refusing to overwrite"
else
  (set -o noclobber; printf '%s\n' "$fpr" > "$FPR_FILE")
  chmod 644 "$FPR_FILE"
fi

# 4. Back up the public files too, and the rotation lineage if one exists.
copy_once "$CERT" "$BACKUP_DIR/valor-release-cert.pem"
copy_once "$FPR_FILE" "$BACKUP_DIR/valor-release-cert.sha256"
if path_taken "$LINEAGE"; then copy_once "$LINEAGE" "$BACKUP_DIR/valor-release.lineage"; fi

# 5. Public note of where the copies are (K4; 05c reads backup_disk for K2).
if [ -z "$recorded" ]; then
  (set -o noclobber; cat > "$BACKUP_NOTE" <<NOTE
# Valor release key: where the copies are. Public, no secrets.
fingerprint=$fpr
key_dir=$KEY_DIR
backup_dir=$TARGET_REAL
backup_fs_uuid=$TARGET_UUID
backup_source=$TARGET_SOURCE
backup_disk=$TARGET_DISK
backup_disk_desc=$(disk_desc "$TARGET_DISK")
backup_written=$(date -Is)
NOTE
  )
  chmod 644 "$BACKUP_NOTE"
  echo "recorded the backup location in $BACKUP_NOTE"
fi

echo
echo "Certificate SHA-256 fingerprint (public, safe to share; goes into Authnkey's privileged_apps.json):"
echo "$fpr"
echo "Copy the lines of $BACKUP_NOTE into the password-manager entry."
echo "Next (required before M4 signing): OFFSITE_DIR=<mounted USB stick> scripts/05c-offsite-backup.sh"
