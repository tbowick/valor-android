#!/usr/bin/env bash
# M1 step 1b: install prerequisites. Idempotent.
# Wiki lists: build-essential python-setuptools python3-distutils (+ python-is-python3 if no `python`).
# On Ubuntu 24.04 / Pop!_OS 24.04 (Python 3.12) python-setuptools and python3-distutils
# have no install candidate (distutils was removed in Python 3.12), so the noble
# equivalents are used: python3-setuptools. JDK: Chromium ships its own in
# src/third_party/jdk, no system JDK needed. install-build-deps.sh --android needs
# the synced tree, so it runs in 04-build-deps.sh after init.
set -euo pipefail
source "$(dirname "$0")/env.sh"
PKGS=(build-essential python3-setuptools python-is-python3)
missing=()
for p in "${PKGS[@]}"; do dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p"); done
if [ ${#missing[@]} -gt 0 ]; then
  echo "apt installing: ${missing[*]}"
  sudo -n apt-get update
  sudo -n DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
else
  echo "apt packages already present: ${PKGS[*]}"
fi
if [ "$(pnpm --version 2>/dev/null || true)" != "$PNPM_VERSION" ]; then
  echo "installing pnpm@$PNPM_VERSION into the nvm node prefix (no sudo)"
  npm install -g "pnpm@$PNPM_VERSION"
fi
echo "python: $(python --version 2>&1)  pnpm: $(pnpm --version)  node: $(node --version)"
