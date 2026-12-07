#!/usr/bin/env bash
# Step 1 of 3 for the Valor release signing key: GENERATE ONLY.
# the maintainer runs this himself in a terminal. keytool asks for the new keystore
# password twice, then once more for the `keytool -list -v` check (R14).
# The password is never an argument, environment variable or file, and is
# never printed or logged. Then run scripts/05b-keygen-backup-export.sh.
#
# Run it in a plain terminal: no `script`, no asciinema, no tmux pipe-pane or
# other input logging (K20). keytool turns echo off, but an input logger
# would still record what you type or paste.
#
# Usage: scripts/05a-keygen-generate.sh
set -euo pipefail
# shellcheck source=scripts/keys-common.sh
source "$(dirname "$0")/keys-common.sh"

require_interactive
find_keytool
check_key_dir

# Refuse to overwrite anything: an existing keystore, a dangling symlink, or a
# stale certificate, fingerprint, rotation lineage or backup note from an
# earlier key (R13, K16).
for p in "$KEYSTORE" "$CERT" "$FPR_FILE" "$LINEAGE" "$BACKUP_NOTE"; do
  if path_taken "$p"; then die "$p already exists (or is a dangling symlink); refusing to overwrite.
      If the keystore exists, run scripts/05b-keygen-backup-export.sh instead.
      If only an older cert, fingerprint, lineage or note exists, it belongs to an earlier key: move it aside."; fi
done

umask 077
mkdir -p "$KEY_DIR"
chmod 700 "$KEY_DIR"
cd "$KEY_DIR"   # K7: a JVM crash file (hs_err_pid*.log) lands here, not in the repo

echo "Creating $KEYSTORE (alias $ALIAS, RSA 4096, 10000 days, \"$DNAME\")."
echo
echo "PASSWORD (K4): generate a NEW long random password in your password manager first:"
echo "  at least 20 random characters (or a 6+ word diceware passphrase), used for nothing else."
echo "  Paste it when keytool asks (twice). Do not make one up; keytool accepts 6 characters,"
echo "  and anything that can read this file can try guesses offline."
echo "  In the same password-manager entry, note where the backups are (05b and 05c add them)."
echo

# PKCS12 uses the keystore password for the key as well.
"$KEYTOOL" -genkeypair -keystore "$KEYSTORE" -storetype PKCS12 -alias "$ALIAS" \
  -keyalg RSA -keysize 4096 -validity 10000 -dname "$DNAME"
chmod 600 "$KEYSTORE"

# R14: read the keystore back (asks for the password once). Shows the alias,
# RSA 4096, validity and the SHA-256 fingerprint.
echo "Checking the new keystore with keytool -list -v (paste the same password):"
if ! "$KEYTOOL" -list -v -keystore "$KEYSTORE" -storetype PKCS12 -alias "$ALIAS"; then
  # K13: the new keystore can't be opened with the password the maintainer meant.
  die "the new keystore can't be opened with the password you typed.
      It hasn't been used or backed up yet, so delete it and run 05a again:
        rm $KEYSTORE && scripts/05a-keygen-generate.sh"
fi

echo
echo "Created $KEYSTORE (mode 600). Next: BACKUP_DIR=<your choice> scripts/05b-keygen-backup-export.sh"
