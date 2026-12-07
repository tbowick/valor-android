# Shared settings and guards for the Valor signing-key scripts (05a, 05b, 05c,
# 06). Sourced, not executed. Nothing here reads, takes or stores a password:
# keytool, apksigner and gpg prompt for it on the terminal themselves.
# shellcheck shell=bash
# The variables below are used by the scripts that source this file.
# shellcheck disable=SC2034

KEY_DIR="${KEY_DIR:-$HOME/.valor-signing}"
KEYSTORE="$KEY_DIR/valor-release.p12"          # secret: never in the repo, vault or logs
CERT="$KEY_DIR/valor-release-cert.pem"         # public certificate
FPR_FILE="$KEY_DIR/valor-release-cert.sha256"  # public: SHA-256 fingerprint, AA:BB:.. form
LINEAGE="$KEY_DIR/valor-release.lineage"       # public-ish: only exists after a v3 key rotation
BACKUP_NOTE="$KEY_DIR/backup-locations.txt"    # public: where the copies are (K4); no secrets
ALIAS="valor"
DNAME="CN=Valor Browser, O=isolectual"
JDK_BIN="${JDK_BIN:-${BUILD_ROOT:-$HOME/valor-build}/brave-browser/src/third_party/jdk/current/bin}"
# Paths the key and its backups must never go into (K4).
# Replace this example path with your own vault path before running the scripts.
VAULT_REAL="$(realpath -m "$HOME/Documents/example-vault")"
REPO_REAL="$(realpath -m "$(dirname "${BASH_SOURCE[0]}")/..")"

die() { echo "FAIL: $*" >&2; exit 1; }

# True if anything is at the path, including a dangling symlink (R13).
path_taken() { [ -e "$1" ] || [ -L "$1" ]; }

# True only for a regular file that is not a symlink.
is_plain_file() { [ -f "$1" ] && [ ! -L "$1" ]; }

# Files and dirs shredded and removed on exit: partial copies (K6) and
# restore-test temp dirs (K3).
_CLEAN_FILES=()
_CLEAN_DIRS=()
_cleanup() {
  local f d
  for f in "${_CLEAN_FILES[@]}"; do
    if [ -f "$f" ] && [ ! -L "$f" ]; then shred -u "$f" 2>/dev/null || rm -f "$f"; fi
  done
  for d in "${_CLEAN_DIRS[@]}"; do
    if [ -d "$d" ]; then
      find "$d" -type f -exec shred -u {} + 2>/dev/null || true
      rm -rf "$d"
    fi
  done
}
trap _cleanup EXIT

# K15: only the bundled JDK (17 or newer) writes PKCS12 with current defaults.
find_keytool() {
  KEYTOOL="$JDK_BIN/keytool"
  { [ -x "$KEYTOOL" ] && [ -x "$JDK_BIN/java" ]; } \
    || die "bundled JDK not found at $JDK_BIN (no fallback to another keytool: older JDKs write weak PKCS12)"
  local v major
  v="$("$JDK_BIN/java" -version 2>&1 | head -n1)"
  major="$(printf '%s\n' "$v" | sed -n 's/.*version "\([0-9][0-9]*\).*/\1/p')"
  { [ -n "$major" ] && [ "$major" -ge 17 ]; } || die "JDK 17 or newer required; $JDK_BIN/java reports: $v"
  echo "keytool: $KEYTOOL ($v)"
}

require_interactive() {
  { [ -t 0 ] && [ -t 1 ] && [ -t 2 ]; } \
    || die "run this yourself in an interactive terminal (no pipes, no tee, no redirection, no script/asciinema/tmux logging)"
  [ "$(id -u)" -ne 0 ] || die "do not run as root"
  # K7: no core dumps, and nothing injected into the JVM or the dynamic linker.
  ulimit -c 0
  unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_JAVA_OPTIONS CLASSPATH LD_PRELOAD LD_LIBRARY_PATH
  local s
  while read -r s; do
    case "$s" in
      ""|/dev/dm-*|/dev/zram*) ;;
      *) echo "WARNING: swap $s may be unencrypted; key material could be paged to it" >&2 ;;
    esac
  done < <(swapon --noheadings --show=NAME 2>/dev/null || true)
}

# K5: KEY_DIR itself must be a real directory owned by this user, not a symlink.
check_key_dir() {
  if path_taken "$KEY_DIR"; then
    [ ! -L "$KEY_DIR" ] || die "$KEY_DIR is a symlink; refusing (it must be a real directory on \$HOME's disk)"
    [ -d "$KEY_DIR" ] || die "$KEY_DIR is not a directory"
    [ -O "$KEY_DIR" ] || die "$KEY_DIR is not owned by you"
  fi
}

# mount_info PATH: "TARGET FSTYPE SOURCE UUID" of the visible mount holding
# PATH (tail -n1: with stacked mounts the last one is the visible one).
# Raw output: findmnt escapes spaces and other special characters as \xNN, so
# each field is one word; decode a field with unesc before using it as a path.
mount_info() { findmnt -n -r -o TARGET,FSTYPE,SOURCE,UUID --target "$1" | tail -n1; }
unesc() { printf '%b' "$1"; }

# lsblk_field DEV FIELD: one lsblk column for one device, trimmed.
lsblk_field() { lsblk -dn -o "$2" "$1" 2>/dev/null | head -n1 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//'; }

# parent_disk DEV: the one physical disk under DEV, as /dev/NAME. Uses
# `lsblk -s` (inverse tree, which follows partitions and dm/LUKS/LVM slaves
# down to the disk). Fails closed, with a message, if any layer is not a
# disk, partition, crypt or LVM device (loop, raid, rom...), if there is no
# disk or more than one (RAID or LVM across disks), or if the disk is virtual
# (zram, ram, nbd, loop: no transport in lsblk TRAN).
parent_disk() {
  local tree bad disks n tran
  tree="$(lsblk -n -r -s -o NAME,TYPE "$1" 2>/dev/null)" || true
  bad="$(printf '%s\n' "$tree" | awk 'NF && $2 !~ /^(disk|part|crypt|lvm|dm)$/ { printf "%s(%s) ", $1, $2 }')"
  if [ -n "$bad" ]; then
    echo "$1 sits on a device that is not a plain disk, partition, LUKS or LVM layer: $bad; use a directory on a plain disk, partition or LUKS volume" >&2
    return 1
  fi
  disks="$(printf '%s\n' "$tree" | awk '$2 == "disk" { print $1 }' | sort -u)"
  n="$(printf '%s' "$disks" | grep -c . || true)"
  if [ "$n" -eq 0 ]; then
    echo "no physical disk found under $1 (lsblk -s shows no TYPE=disk); use a directory on a plain disk, partition or LUKS volume" >&2
    return 1
  fi
  if [ "$n" -gt 1 ]; then
    echo "$1 spans more than one disk ($(printf '%s' "$disks" | tr '\n' ' ')); refusing because the disk checks would be ambiguous; use a directory on a single-disk volume" >&2
    return 1
  fi
  tran="$(lsblk_field "/dev/$disks" TRAN)"
  case "$disks" in zram*|ram*|nbd*|loop*) tran="" ;; esac
  case "$tran" in iscsi|fc|fcoe) tran="" ;; esac  # network block devices are not a local disk
  if [ -z "$tran" ]; then
    echo "/dev/$disks (under $1) is a virtual block device (no transport such as usb, sata or nvme); use a real disk" >&2
    return 1
  fi
  echo "/dev/$disks"
}

# disk_of PATH: parent disk of the filesystem holding PATH.
disk_of() {
  local target="" fstype="" src="" uuid=""
  read -r target fstype src uuid < <(mount_info "$1") || true
  src="$(unesc "${src%%\[*}")"
  case "$src" in /dev/*) ;; *) return 1 ;; esac
  parent_disk "$src"
}

# disk_desc DISK: "MODEL, serial SERIAL, TRAN" for the maintainer to recognise the device.
disk_desc() {
  echo "model '$(lsblk_field "$1" MODEL)', serial '$(lsblk_field "$1" SERIAL)', transport '$(lsblk_field "$1" TRAN)'"
}

# require_separate_disk NAME PATH (R12, K1, K4, K5). PATH must:
#   - resolve (realpath, symlinks followed) outside the vault, the repo and KEY_DIR
#   - sit on a mounted filesystem other than the root filesystem
#   - be a real block-device filesystem: not tmpfs/ramfs/overlay/squashfs,
#     not FUSE, not a network mount, and with a /dev/ source
#   - be on a different physical disk from $HOME and KEY_DIR
# Fails closed: an unmounted disk resolves to / and is refused.
# Sets TARGET_REAL, TARGET_MOUNT, TARGET_SOURCE, TARGET_UUID, TARGET_DISK.
require_separate_disk() {
  local name="$1" p="$2" a fstype="" dev_home dev_p home_disk key_disk kd_real
  TARGET_MOUNT=""; TARGET_SOURCE=""; TARGET_UUID=""; TARGET_DISK=""
  [ -n "$p" ] || die "$name is required (no default; you choose the location)"
  case "$p" in /*) ;; *) die "$name must be an absolute path" ;; esac
  TARGET_REAL="$(realpath -m "$p")"
  kd_real="$(realpath -m "$KEY_DIR")"
  case "$TARGET_REAL/" in
    "$VAULT_REAL/"*) die "$name ($p -> $TARGET_REAL) is inside the vault ($VAULT_REAL)" ;;
    "$REPO_REAL/"*) die "$name ($p -> $TARGET_REAL) is inside the repo ($REPO_REAL)" ;;
    "$kd_real/"*) die "$name ($p -> $TARGET_REAL) is inside $KEY_DIR" ;;
  esac
  a="$TARGET_REAL"
  while ! path_taken "$a"; do a="$(dirname "$a")"; done
  { [ -d "$a" ] && [ ! -L "$a" ]; } || die "$name: $a is not a plain directory"
  read -r TARGET_MOUNT fstype TARGET_SOURCE TARGET_UUID < <(mount_info "$a") || true
  [ -n "$TARGET_MOUNT" ] || die "$name: cannot find the mount for $a"
  TARGET_MOUNT="$(unesc "$TARGET_MOUNT")"
  [ "$TARGET_MOUNT" != "/" ] || die "$name ($p) is on the root filesystem; is the disk mounted?"
  mountpoint -q "$TARGET_MOUNT" || die "$name: $TARGET_MOUNT is not a mountpoint"
  case "$fstype" in
    tmpfs|ramfs|devtmpfs|overlay|squashfs|fuse|fuse.*|fuseblk|nfs|nfs4|nfs*|cifs|smb3|9p)
      die "$name ($p) is on filesystem type '$fstype' (RAM, overlay, FUSE or network); use a real disk" ;;
  esac
  TARGET_SOURCE="$(unesc "${TARGET_SOURCE%%\[*}")"
  case "$TARGET_SOURCE" in
    /dev/*) ;;
    *) die "$name ($p) source '$TARGET_SOURCE' is not a block device under /dev/" ;;
  esac
  dev_home="$(stat -c %d "$HOME")"; dev_p="$(stat -c %d "$a")"
  [ "$dev_home" != "$dev_p" ] || die "$name ($p) is on the same device as \$HOME"
  TARGET_DISK="$(parent_disk "$TARGET_SOURCE")" || die "$name: cannot resolve the physical disk of $TARGET_SOURCE (see the message above); nothing was written"
  home_disk="$(disk_of "$HOME")" || die "cannot resolve the physical disk of \$HOME"
  [ "$TARGET_DISK" != "$home_disk" ] || die "$name ($p) is on the same disk as \$HOME ($home_disk)"
  key_disk="$(disk_of "$(dirname "$KEY_DIR")")" || die "cannot resolve the physical disk of $KEY_DIR"
  [ "$TARGET_DISK" != "$key_disk" ] || die "$name ($p) is on the same disk as $KEY_DIR ($key_disk)"
  echo "$name OK: $p (mount $TARGET_MOUNT, $fstype on $TARGET_SOURCE, disk $TARGET_DISK: $(disk_desc "$TARGET_DISK"); \$HOME is on $home_disk)"
}

# note_get KEY: last value recorded for KEY in BACKUP_NOTE.
note_get() {
  is_plain_file "$BACKUP_NOTE" || return 0
  sed -n "s/^$1=//p" "$BACKUP_NOTE" | tail -n1
}

# The certificate's SHA-256 in the AA:BB:... form used by privileged_apps.json.
cert_fingerprint() {
  openssl x509 -in "$1" -noout -fingerprint -sha256 | sed 's/^[^=]*=//' | tr 'a-f' 'A-F'
}

# read_fpr FILE: the recorded fingerprint, from a plain file only (K17).
read_fpr() {
  is_plain_file "$1" || die "$1 is missing or not a regular file"
  head -n1 "$1"
}

# copy_once SRC DST (K6): copy SRC to DST (mode 600) unless DST already holds
# the same bytes. Copies to DST.partial.PID first, syncs and compares it, then
# renames it into place with mv -n. A partial file is shredded on exit, so an
# interrupted copy never blocks a rerun. Refuses to replace anything
# different, a symlink or a dangling path.
copy_once() {
  local s="$1" d="$2" part
  if path_taken "$d"; then
    is_plain_file "$d" || die "$d exists and is not a regular file; refusing"
    if cmp -s "$s" "$d"; then echo "already backed up: $d"; return 0; fi
    die "$d exists with different contents; refusing to overwrite.
      existing: $(stat -c %s "$d") bytes, sha256 $(sha256sum < "$d" | cut -d' ' -f1)
      source:   $(stat -c %s "$s") bytes, sha256 $(sha256sum < "$s" | cut -d' ' -f1)
      If the existing file is smaller, it is probably a truncated copy of this key:
      delete $d and rerun. Otherwise it belongs to another key: move it aside first."
  fi
  part="$d.partial.$$"
  path_taken "$part" && die "$part exists; refusing"
  _CLEAN_FILES+=("$part")
  cp "$s" "$part"
  chmod 600 "$part"
  sync -f "$part"
  cmp "$s" "$part" || die "copy to $part does not match $s"
  mv -n "$part" "$d"
  path_taken "$part" && die "$d appeared while copying; refusing to overwrite it"
  sync -f "$d"
  echo "backed up: $d"
}
