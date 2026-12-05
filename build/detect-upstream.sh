#!/usr/bin/env bash
# Prints the latest upstream Alpine cloud-image version on stdout (single line).
#
# Alpine publishes versioned cloud images at
#   https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/cloud/
# (naming schemes below). The directory also carries `*-tiny-*` and
# `*-metal-*` flavors we deliberately ignore; we track the plain
# `cloudinit-r0`.
# `latest-stable` redirects to the current stable branch (e.g. v3.23) but the
# directory contains every minor release built for that branch: we pick the
# highest semver match.
#
# Format: X.Y.Z (semver). Git tag: v<VERSION>.
#
# Runs in the upstream-watch reusable workflow (no KVM needed): keep it
# portable bash + curl + GNU sort/grep only.

set -euo pipefail

URL='https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/cloud/'

listing=$(curl -fsL "$URL")
if [[ -z "$listing" ]]; then
  echo "::error::could not fetch directory listing from $URL" >&2
  exit 1
fi

# Extract every X.Y.Z from the cloud-init image names, sort by semver and
# keep the highest. Two naming schemes:
#   - up to 3.24: `generic_alpine-<v>-x86_64-bios-cloudinit-r0.qcow2` (one
#     image per firmware, UEFI follows the same version);
#   - from 3.25: `alpine-<v>-x86_64-cloudinit-r0.qcow2`, a single image that
#     boots with BIOS and UEFI (Limine bootloader).
# The `-cloudinit-r0\.qcow2` anchor keeps us off the `tiny` and `metal` flavors.
version=$(printf '%s\n' "$listing" \
  | grep -oE '(generic_alpine-[0-9]+\.[0-9]+\.[0-9]+-x86_64-bios|alpine-[0-9]+\.[0-9]+\.[0-9]+-x86_64)-cloudinit-r0\.qcow2' \
  | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' \
  | sort -uV \
  | tail -n1)

if [[ -z "$version" ]]; then
  echo "::error::no Alpine cloud-init qcow2 image found in $URL" >&2
  exit 1
fi

printf '%s\n' "$version"
