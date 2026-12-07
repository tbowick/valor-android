#!/usr/bin/env bash
# Self-test for the guard logic of scripts/05a, 05b, 05c (and 06's TTY check).
# It CANNOT create a real key or touch real data:
#   - HOME points at a throwaway temp dir. The "bundled JDK" under it holds a
#     stub keytool (writes a placeholder, copies a public CA cert from
#     /etc/ssl/certs) and a stub java (prints a version).
#   - gpg on PATH is a stub that copies bytes (no encryption).
#   - findmnt, lsblk and mountpoint on PATH are stubs that answer from the
#     tables in $STUB_MOUNTS and $STUB_DISKS, so the disk checks can be tested
#     with fake disks. The scripts' checks are unchanged; the real tools are
#     only replaced for this test, through PATH.
# Needs `script` (util-linux) for a pseudo-TTY.
#
# Usage: scripts/tests/05-keygen-selftest.sh
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d /tmp/valor-selftest.XXXXXX)"
SHM="$(mktemp -d /dev/shm/valor-selftest.XXXXXX)"
trap 'rm -rf "$T" "$SHM"' EXIT
STUB_LOG="$T/stub.log"; : > "$STUB_LOG"
PUBCERT="$(find /etc/ssl/certs -maxdepth 1 -name '*.pem' -print -quit)"
[ -n "$PUBCERT" ] || { echo "no public CA cert found in /etc/ssl/certs"; exit 1; }
mkdir -p "$T/bin"

# make_home DIR [JAVA_VERSION]: a fake HOME with a stub bundled JDK.
make_home() {
  local ver="${2:-25.0.4.1}" jb="$1/valor-build/brave-browser/src/third_party/jdk/current/bin"
  mkdir -p "$jb"
  cat > "$jb/keytool" <<STUB
#!/usr/bin/env bash
# STUB: never creates a key.
echo "keytool-stub \$*" >> "$STUB_LOG"
ks=""; out=""; mode=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -keystore) ks="\$2"; shift ;;
    -file) out="\$2"; shift ;;
    -genkeypair|-exportcert|-list|-certreq) mode="\$1" ;;
  esac
  shift
done
case "\$mode" in
  -genkeypair) printf 'STUB-PLACEHOLDER-NOT-A-KEY\n' > "\$ks" ;;
  -exportcert) cp "$PUBCERT" "\$out" ;;
  -list) [ -z "\${STUB_LIST_FAIL:-}" ] || { echo "keytool error: wrong password" >&2; exit 1; }; echo "stub: keystore listed" ;;
  -certreq) echo "STUB-CSR" > "\$out" ;;
esac
STUB
  printf '#!/bin/sh\necho "openjdk version \\"%s\\" 2026-08-18 LTS" >&2\n' "$ver" > "$jb/java"
  chmod +x "$jb/keytool" "$jb/java"
}

cat > "$T/bin/gpg" <<STUB
#!/usr/bin/env bash
# STUB: copies bytes, encrypts nothing.
echo "gpg-stub \$*" >> "$STUB_LOG"
out=""; mode=""; last=""
while [ \$# -gt 0 ]; do
  case "\$1" in --output) out="\$2"; shift ;; --symmetric|--decrypt) mode="\$1" ;; esac
  last="\$1"; shift
done
case "\$mode" in
  --symmetric) cat > "\$out" ;;
  --decrypt) cat "\$last" ;;
  *) exit 2 ;;
esac
STUB
# findmnt -n -r -o TARGET,FSTYPE,SOURCE,UUID --target P: longest prefix in STUB_MOUNTS
# (lines: PREFIX FSTYPE SOURCE UUID; the mount target is PREFIX, with spaces
# written as \x20 as real `findmnt -r` does). Default: / on nvme0n1p3.
cat > "$T/bin/findmnt" <<'STUB'
#!/usr/bin/env bash
p="${*: -1}"; best="/"; line="/ ext4 /dev/nvme0n1p3 ROOT-UUID"
while read -r pre fs src uuid; do
  [ -n "$pre" ] || continue
  d="$(printf '%b' "$pre")"
  case "$p/" in "$d/"*) if [ ${#d} -gt ${#best} ]; then best="$d"; line="$pre $fs $src $uuid"; fi ;; esac
done < "$STUB_MOUNTS"
echo "$line"
STUB
cat > "$T/bin/mountpoint" <<'STUB'
#!/usr/bin/env bash
p="${*: -1}"; [ "$p" = / ] && exit 0
while read -r pre _; do [ "$(printf '%b' "$pre")" = "$p" ] && exit 0; done < "$STUB_MOUNTS"; exit 1
STUB
# lsblk from STUB_DISKS (NAME PKNAME TYPE RM HOTPLUG TRAN MODEL SERIAL; - = empty;
# PKNAME may list several parents, comma-separated):
#   lsblk -dn -o FIELD DEV        one field
#   lsblk -n -r -s -o NAME,TYPE DEV  DEV and all its ancestors (inverse tree)
cat > "$T/bin/lsblk" <<'STUB'
#!/usr/bin/env bash
dev="${*: -1}"; f=""; inv=""
while [ $# -gt 0 ]; do case "$1" in -o) f="$2" ;; -s) inv=1 ;; esac; shift; done
row() { local name pk type rm hp tran model serial
  while read -r name pk type rm hp tran model serial; do
    [ "$name" = "$1" ] && { echo "$name $pk $type $rm $hp $tran $model $serial"; return 0; }
  done < "$STUB_DISKS"; return 1; }
walk() { local r name pk type p; r="$(row "$1")" || return 1; read -r name pk type _ <<<"$r"
  echo "$name $type"; [ "$pk" = - ] && return 0
  for p in ${pk//,/ }; do walk "$p" || return 1; done; }
n="${dev##*/}"
if [ -n "$inv" ]; then walk "$n" && exit 0; echo "lsblk: $dev: not a block device" >&2; exit 32; fi
r="$(row "$n")" || { echo "lsblk: $dev: not a block device" >&2; exit 32; }
read -r name pk type rm hp tran model serial <<<"$r"
case "$f" in PKNAME) v="$pk";; TYPE) v="$type";; RM) v="$rm";; HOTPLUG) v="$hp";; TRAN) v="$tran";;
  MODEL) v="$model";; SERIAL) v="$serial";; *) exit 1;; esac
[ "$v" = - ] && v=""; echo "$v"
STUB
chmod +x "$T/bin/"*

FAKE_HOME="$T/home"; make_home "$FAKE_HOME"
KD="$FAKE_HOME/.valor-signing"
STUB_MOUNTS="$T/mounts"; STUB_DISKS="$T/disks"
# Fake disks: nvme0n1 = $HOME's (internal), nvme1n1 = second internal NVMe,
# sdz = USB disk (BACKUP), sdy = USB stick (OFFSITE).
cat > "$STUB_DISKS" <<'D'
nvme0n1 - disk 0 0 nvme STUB_NVME0 N0SERIAL
nvme0n1p3 nvme0n1 part 0 0 - - -
nvme0n1p4 nvme0n1 part 0 0 - - -
nvme1n1 - disk 0 0 nvme STUB_NVME1 N1SERIAL
nvme1n1p1 nvme1n1 part 0 0 - - -
cryptdata nvme1n1p1 crypt 0 0 - - -
sdz - disk 0 1 usb STUB_USB_SSD ZSERIAL
sdz1 sdz part 0 1 - - -
luks-sdz sdz crypt 0 1 - - -
vg-lv cryptlv lvm 0 0 - - -
cryptlv nvme1n1p2 crypt 0 0 - - -
nvme1n1p2 nvme1n1 part 0 0 - - -
sdv - disk 0 1 usb STUB_V VSERIAL
sdw - disk 0 1 usb STUB_W WSERIAL
raid-lv sdv,sdw lvm 0 0 - - -
loop7 - loop 0 0 - - -
mixed-lv sdv,loop7 lvm 0 0 - - -
zram1 - disk 0 0 - - -
sdi - disk 0 0 iscsi IET-VIRTUAL-DISK -
sdz2 sdz part 0 1 - - -
sdy - disk 1 1 usb STUB_STICK YSERIAL123
sdy1 sdy part 1 1 - - -
D
# Each fake mount is a real dir under $SHM (a different device from /tmp).
: > "$STUB_MOUNTS"
mnt() { mkdir -p "$SHM/$1"; echo "$(printf '%s' "$SHM/$1" | sed 's/ /\\x20/g') $2 $3 UUID-${1// /_}" >> "$STUB_MOUNTS"; }
mnt ok        ext4  /dev/mapper/luks-sdz   # LUKS on a whole USB disk, like backup drive on sda
mnt ok2       ext4  /dev/sdz2
mnt luks      ext4  /dev/mapper/cryptdata
mnt "usb stick" vfat /dev/sdy1           # space in the mount path, like 'backup drive'
mnt lvm       ext4  /dev/mapper/vg-lv
mnt raid      ext4  /dev/mapper/raid-lv
mnt loopy     ext4  /dev/loop7
mnt samedisk  ext4  /dev/nvme0n1p4
mnt nondev    ext4  server:/export
for fs in tmpfs ramfs overlay squashfs fuse.sshfs fuseblk nfs nfs4 cifs smb3 9p; do mnt "fs-$fs" "$fs" /dev/sdz1; done
mnt realtmpfs tmpfs tmpfs

# Safety interlocks: the stubs must be what the scripts find.
for c in gpg findmnt lsblk mountpoint; do
  [ "$(PATH="$T/bin:/usr/bin:/bin" bash -c "command -v $c")" = "$T/bin/$c" ] || { echo "stub $c not first on PATH"; exit 1; }
done
[ ! -e "$KD" ] || exit 1

pass=0; fail=0
# run NAME EXPECT TTY [ENV=VAL...] -- SCRIPT [ARGS]
#   EXPECT: ok, or fail:TEXT (non-zero exit AND TEXT in the output).
#   TTY: yes, no, or yes:INPUT (INPUT is typed into the pty).
run() {
  local name="$1" expect="$2" tty="$3"; shift 3
  local envs=(); while [ "$1" != "--" ]; do envs+=("$1"); shift; done; shift
  local cmd rc out e a want=""
  cmd="env -i HOME='$FAKE_HOME' PATH='$T/bin:/usr/bin:/bin' TERM=dumb STUB_MOUNTS='$STUB_MOUNTS' STUB_DISKS='$STUB_DISKS'"
  for e in "${envs[@]}"; do cmd+=" '$e'"; done
  cmd+=" bash '$REPO/scripts/$1'"; shift
  for a in "$@"; do cmd+=" '$a'"; done
  set +e
  case "$tty" in
    yes) out="$(script -qec "$cmd" /dev/null </dev/null 2>&1)"; rc=$? ;;
    yes:*) out="$(printf '%s\n' "${tty#yes:}" | script -qec "$cmd" /dev/null 2>&1)"; rc=$? ;;
    *) out="$(bash -c "$cmd" </dev/null 2>&1)"; rc=$? ;;
  esac
  set -e
  out="$(printf '%s\n' "$out" | tr -d '\r')"
  case "$expect" in fail:*) want="${expect#fail:}" ;; esac
  if { [ "$expect" = ok ] && [ $rc -eq 0 ]; } \
     || { [ -n "$want" ] && [ $rc -ne 0 ] && grep -qF -- "$want" <<<"$out"; }; then
    pass=$((pass+1)); echo "PASS  $name"
    [ -z "$want" ] || printf '      reason: %s\n' "$(grep -m1 -e 'FAIL:' -e 'usage' <<<"$out")"
  else
    fail=$((fail+1)); echo "FAIL  $name (rc=$rc, expected $expect)"; printf '%s\n' "$out" | sed 's/^/      /'
  fi
}
# check NAME COMMAND...: a pass/fail assertion on a command's exit status.
check() {
  local name="$1"; shift
  if "$@"; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name"; fi
}
nstub() { grep -c -- "$1" "$STUB_LOG" || true; }

# ---- 05a
run "05a refuses without a TTY"                    "fail:interactive terminal" no -- 05a-keygen-generate.sh
make_home "$T/oldjdk" 1.8.0_402
run "05a refuses a JDK older than 17 (K15)"        "fail:JDK 17 or newer" yes "HOME=$T/oldjdk" -- 05a-keygen-generate.sh
mkdir -p "$T/nojdk"
run "05a refuses without the bundled JDK (K15)"    "fail:bundled JDK not found" yes "HOME=$T/nojdk" -- 05a-keygen-generate.sh
run "05a generates into an empty key dir"          ok yes -- 05a-keygen-generate.sh
check "keystore 600, key dir 700" test "$(stat -c %a "$KD/valor-release.p12" 2>/dev/null) $(stat -c %a "$KD" 2>/dev/null)" = "600 700"
check "05a ran keytool -list -v" grep -q -- '-list -v' "$STUB_LOG"
run "05a refuses when the keystore exists"         "fail:already exists" yes -- 05a-keygen-generate.sh
make_home "$T/listfail"
run "05a explains a failed -list -v (K13)"         "fail:can't be opened with the password" yes "HOME=$T/listfail" STUB_LIST_FAIL=1 -- 05a-keygen-generate.sh
make_home "$T/lineage"; mkdir -p "$T/lineage/.valor-signing"; echo old > "$T/lineage/.valor-signing/valor-release.lineage"
run "05a refuses a stale lineage file (K16)"       "fail:valor-release.lineage already exists" yes "HOME=$T/lineage" -- 05a-keygen-generate.sh
make_home "$T/symkd"; mkdir -p "$T/elsewhere"; ln -s "$T/elsewhere" "$T/symkd/.valor-signing"
run "05a refuses a symlinked key dir (K5)"         "fail:is a symlink" yes "HOME=$T/symkd" -- 05a-keygen-generate.sh

# ---- disk resolution (parent_disk) on its own
# shellcheck disable=SC2016  # $1/$2 expand in the inner bash, on purpose
resolve() { env -i HOME="$FAKE_HOME" PATH="$T/bin:/usr/bin:/bin" STUB_DISKS="$STUB_DISKS" \
  bash -c 'source "$1/scripts/keys-common.sh" && parent_disk "$2"; echo "rc=$?"' _ "$REPO" "$1" 2>&1; }
# resolves DEV WANT: parent_disk prints exactly WANT and returns 0.
resolves() { [ "$(resolve "$1")" = "$2
rc=0" ]; }
# refuses DEV TEXT: parent_disk returns 1, prints no bare /dev/NAME result, and says TEXT.
refuses() { local o; o="$(resolve "$1")"; [ "${o##*$'\n'}" = rc=1 ] && grep -qF -- "$2" <<<"$o" && ! grep -qx '/dev/[^ ]*' <<<"$o"; }
check "parent_disk: partition -> disk"                resolves /dev/nvme0n1p3 /dev/nvme0n1
check "parent_disk: LUKS on a whole disk -> disk"     resolves /dev/mapper/luks-sdz /dev/sdz
check "parent_disk: LUKS on a partition -> disk"      resolves /dev/mapper/cryptdata /dev/nvme1n1
check "parent_disk: LVM on LUKS on a partition -> disk" resolves /dev/mapper/vg-lv /dev/nvme1n1
check "parent_disk: two disks -> fails closed"        refuses /dev/mapper/raid-lv "spans more than one disk"
check "parent_disk: loop device -> fails closed"      refuses /dev/loop7 "loop7(loop)"
check "parent_disk: LV on a disk plus a loop -> fails closed" refuses /dev/mapper/mixed-lv "loop7(loop)"
check "parent_disk: zram 'disk' -> fails closed"      refuses /dev/zram1 "is a virtual block device"
check "parent_disk: iSCSI disk -> fails closed"        refuses /dev/sdi "is a virtual block device"
check "parent_disk: unknown device -> fails closed"   refuses /dev/nosuch "no physical disk found under /dev/nosuch"
run "05b fails closed on a volume spanning two disks" "fail:spans more than one disk" yes "BACKUP_DIR=$SHM/raid/bk" -- 05b-keygen-backup-export.sh
run "05b fails closed on a loop device"              "fail:/dev/loop7 sits on a device that is not a plain disk" yes "BACKUP_DIR=$SHM/loopy/bk" -- 05b-keygen-backup-export.sh

# ---- 05b: K1, K4, K5 refusals (nothing may be created)
run "05b refuses without BACKUP_DIR"               "fail:BACKUP_DIR is required" yes -- 05b-keygen-backup-export.sh
run "05b refuses a relative BACKUP_DIR"            "fail:must be an absolute path" yes BACKUP_DIR=rel/dir -- 05b-keygen-backup-export.sh
run "05b refuses the root fs (unmounted disk)"     "fail:on the root filesystem" yes "BACKUP_DIR=$T/mnt/not-mounted/bk" -- 05b-keygen-backup-export.sh
for fs in tmpfs ramfs overlay squashfs fuse.sshfs fuseblk nfs nfs4 cifs smb3 9p; do
  run "05b refuses fstype $fs (K1)"                "fail:filesystem type '$fs'" yes "BACKUP_DIR=$SHM/fs-$fs/bk" -- 05b-keygen-backup-export.sh
done
run "05b refuses a tmpfs RAM disk stand-in (K1)"   "fail:filesystem type 'tmpfs'" yes "BACKUP_DIR=$SHM/realtmpfs/bk" -- 05b-keygen-backup-export.sh
run "05b refuses a non-/dev source (K1)"           "fail:is not a block device under /dev/" yes "BACKUP_DIR=$SHM/nondev/bk" -- 05b-keygen-backup-export.sh
run "05b refuses another partition of \$HOME's disk (K5)" "fail:same disk as \$HOME" yes "BACKUP_DIR=$SHM/samedisk/bk" -- 05b-keygen-backup-export.sh
mkdir -p "$FAKE_HOME/Documents/example-vault/example-folder"
ln -s "$FAKE_HOME/Documents/example-vault/example-folder" "$SHM/ok/to-vault"
run "05b refuses a symlink into the vault (K4)"    "fail:is inside the vault" yes "BACKUP_DIR=$SHM/ok/to-vault/bk" -- 05b-keygen-backup-export.sh
ln -s "$REPO/docs" "$SHM/ok/to-repo"
run "05b refuses a symlink into the repo (K4)"     "fail:is inside the repo" yes "BACKUP_DIR=$SHM/ok/to-repo/bk" -- 05b-keygen-backup-export.sh
run "05b refuses a ../ path into the repo (K4)"    "fail:is inside the repo" yes "BACKUP_DIR=$REPO/scripts/../docs/bk" -- 05b-keygen-backup-export.sh
check "refused paths were not created" test ! -e "$T/mnt" -a ! -e "$SHM/fs-tmpfs/bk" -a ! -e "$SHM/samedisk/bk" -a ! -e "$FAKE_HOME/Documents/example-vault/example-folder/bk" -a ! -e "$REPO/docs/bk"

# ---- 05b positive (fake USB SSD sdz1, via the stubs)
run "05b backs up and exports (real-disk stub)"    ok yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
for f in valor-release.p12 valor-release-cert.pem valor-release-cert.sha256; do
  check "backup matches: $f" cmp -s "$KD/$f" "$SHM/ok/bk/$f"
done
check "backup 600, backup dir 700" test "$(stat -c %a "$SHM/ok/bk/valor-release.p12" 2>/dev/null) $(stat -c %a "$SHM/ok/bk" 2>/dev/null)" = "600 700"
check "note records backup_disk=/dev/sdz" grep -qx 'backup_disk=/dev/sdz' "$KD/backup-locations.txt"
check "no .partial files left" test -z "$(find "$SHM/ok/bk" -name '*.partial.*')"
n_export="$(nstub -exportcert)"
run "05b rerun is idempotent"                      ok yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
check "rerun did not export again" test "$(nstub -exportcert)" = "$n_export"
run "05b refuses a second, different BACKUP_DIR"   "fail:a backup is already recorded" yes "BACKUP_DIR=$SHM/ok2/bk" -- 05b-keygen-backup-export.sh
cp "$SHM/ok/bk/valor-release.p12" "$T/save.p12"
head -c 5 "$T/save.p12" > "$SHM/ok/bk/valor-release.p12"
run "05b explains a truncated backup (K6)"         "fail:probably a truncated copy" yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
rm "$SHM/ok/bk/valor-release.p12"; ln -s "$SHM/nowhere" "$SHM/ok/bk/valor-release.p12"
run "05b refuses a dangling symlink backup"        "fail:is not a regular file" yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
rm "$SHM/ok/bk/valor-release.p12"; echo stale > "$SHM/ok/bk/valor-release.p12.partial.1"
run "05b recovers after an interrupted copy (K6)"  ok yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
check "recovered backup matches" cmp -s "$T/save.p12" "$SHM/ok/bk/valor-release.p12"

# ---- 05c: K2
run "05c refuses without OFFSITE_DIR"              "fail:OFFSITE_DIR is required" yes -- 05c-offsite-backup.sh
run "05c refuses a tmpfs OFFSITE_DIR (K1)"         "fail:filesystem type 'tmpfs'" yes "OFFSITE_DIR=$SHM/realtmpfs/v" -- 05c-offsite-backup.sh
run "05c refuses \$HOME's disk (K2)"               "fail:same disk as \$HOME" yes "OFFSITE_DIR=$SHM/samedisk/v" -- 05c-offsite-backup.sh
run "05c refuses BACKUP_DIR's disk (K2)"           "fail:same disk as BACKUP_DIR" yes "OFFSITE_DIR=$SHM/ok2/v" -- 05c-offsite-backup.sh
run "05c refuses LVM-on-LUKS on an internal disk (K2)" "fail:is on /dev/nvme1n1, which is not removable" yes "OFFSITE_DIR=$SHM/lvm/v" -- 05c-offsite-backup.sh
run "05c refuses a non-removable disk, LUKS walked to its disk (K2)"        "fail:is on /dev/nvme1n1, which is not removable" yes "OFFSITE_DIR=$SHM/luks/v" -- 05c-offsite-backup.sh
ln -s "$FAKE_HOME/Documents/example-vault" "$SHM/usb stick/to-vault"
run "05c refuses a symlink into the vault (K4)"    "fail:is inside the vault" yes "OFFSITE_DIR=$SHM/usb stick/to-vault/v" -- 05c-offsite-backup.sh
run "05c stops unless the stick is confirmed (K2)" "fail:not confirmed" yes:no "OFFSITE_DIR=$SHM/usb stick/v" -- 05c-offsite-backup.sh
check "nothing written to unconfirmed stick" test ! -e "$SHM/usb stick/v"
run "05c writes the archive on the stick"          ok yes:yes "OFFSITE_DIR=$SHM/usb stick/v" -- 05c-offsite-backup.sh
arch="$(find "$SHM/usb stick/v" -name 'valor-signing-*.tar.gpg' -print -quit)"
check "archive, .sha256 and README-restore written (K18)" test -n "$arch" -a -f "$arch.sha256" -a -n "$(find "$SHM/usb stick/v" -name 'README-restore-*.txt')"
check "gpg used loopback pinentry (K12)" grep -q -- 'gpg-stub --pinentry-mode loopback --no-symkey-cache --symmetric' "$STUB_LOG"
check "05c did not run the restore test itself (K3)" test "$(nstub 'gpg-stub.*--decrypt')" = 0
check "05c recorded the stick's model and serial" bash -c "grep -q 'offsite_disk_desc=.*STUB_STICK.*YSERIAL123' '$KD/backup-locations.txt'"
check "no .partial left on the stick" test -z "$(find "$SHM/usb stick/v" -name '*.partial')"
run "05c refuses a second archive the same day"    "fail:already exists" yes:yes "OFFSITE_DIR=$SHM/usb stick/v" -- 05c-offsite-backup.sh
n_restore="$(find /dev/shm -maxdepth 1 -name 'valor-restore.*' | wc -l)"
run "05c --restore-test passes"                    ok yes -- 05c-offsite-backup.sh --restore-test "$arch"
check "restore test used the private key (keytool -certreq, K3)" grep -q -- '-certreq' "$STUB_LOG"
check "restore test recorded in the note" grep -q '^restore_test_passed=' "$KD/backup-locations.txt"
check "restore temp dirs shredded" test "$(find /dev/shm -maxdepth 1 -name 'valor-restore.*' | wc -l)" = "$n_restore"
cp "$arch" "$SHM/usb stick/bad.tar.gpg"; sed "s/  .*/  bad.tar.gpg/" "$arch.sha256" > "$SHM/usb stick/bad.tar.gpg.sha256"
printf 'X' >> "$SHM/usb stick/bad.tar.gpg"
run "05c --restore-test refuses a damaged archive (K3)" "fail:damaged" yes -- 05c-offsite-backup.sh --restore-test "$SHM/usb stick/bad.tar.gpg"
# An archive whose fingerprint file disagrees with the local one.
mkdir -p "$T/forge"; tar -C "$T/forge" -xf "$arch"   # the stub "encryption" is a plain tar
echo "00:11" > "$T/forge/valor-release-cert.sha256"
(cd "$T/forge" && sha256sum valor-release.p12 valor-release-cert.pem valor-release-cert.sha256 > MANIFEST.sha256 && tar -cf "$SHM/usb stick/forged.tar.gpg" valor-release.p12 valor-release-cert.pem valor-release-cert.sha256 MANIFEST.sha256)
(cd "$SHM/usb stick" && sha256sum forged.tar.gpg > forged.tar.gpg.sha256)
run "05c --restore-test refuses a fingerprint mismatch (K3)" "fail:does not match the restored fingerprint file" yes -- 05c-offsite-backup.sh --restore-test "$SHM/usb stick/forged.tar.gpg"
run "05c --restore-test refuses a missing .sha256" "fail:.sha256 not found" yes -- 05c-offsite-backup.sh --restore-test "$T/save.p12"

# ---- 05a/05b with a dangling keystore symlink, and 06
rm -rf "$KD"; mkdir -p "$KD"; ln -s "$T/gone.p12" "$KD/valor-release.p12"
run "05a refuses a dangling keystore symlink"      "fail:already exists" yes -- 05a-keygen-generate.sh
run "05b refuses a symlinked keystore"             "fail:is missing or not a regular file" yes "BACKUP_DIR=$SHM/ok/bk" -- 05b-keygen-backup-export.sh
run "06 refuses without a TTY"                     "fail:interactive terminal" no -- 06-sign-apk.sh

check "no -storepass/-keypass ever passed to keytool" bash -c "grep -q -- -genkeypair '$STUB_LOG' && ! grep -q -- 'storepass\\|keypass' '$STUB_LOG'"
check "no --passphrase ever passed to gpg" bash -c "! grep -q -- '--passphrase' '$STUB_LOG'"
echo "== self-test: $pass passed, $fail failed (stub keytool, java, gpg, findmnt, lsblk, mountpoint; no real key created)"
[ "$fail" -eq 0 ]
