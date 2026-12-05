#!/usr/bin/env bash
# Customize hook called by the build-libguestfs-image reusable workflow.
# Receives the qcow2 path as $1. Runs inside the stackopshq builder
# container with /dev/kvm exposed.
#
# Alpine cloud images (the `generic_*-cloudinit-*` variant) ship with
# cloud-init, openssh, and a default user already configured. Our job is
# to:
#   - add qemu-guest-agent (not in the upstream image) + enable at boot
#   - wire the serial console (so cloud / hypervisor consoles work)
#   - purge the apk cache + transient files
#
# We do NOT install cloud-init: it's already there.
# We do NOT install openssh-server: it's already there.
# We do NOT pin the cloud-init datasource_list here: the org reusable
#   workflow injects that policy via a cloud.cfg.d drop-in after this
#   script runs (see the note above the virt-customize call).
# We do NOT `apk upgrade` at build time: see the note below.

set -euo pipefail

QCOW2="${1:?usage: customize.sh <path-to-qcow2>}"
CONFIG_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/config"

if [[ ! -f "$QCOW2" ]]; then
  echo "::error::qcow2 not found: $QCOW2" >&2
  exit 1
fi

echo "[customize] target: $QCOW2"
echo "[customize] config: $CONFIG_DIR"

# NOTE: Alpine cloud images ship with a tightly-sized rootfs: a full
# `apk upgrade` pulls a new kernel (~70 MB) and fails with "No space
# left on device". We skip upgrade at build time (alpaquita-style):
# upstream point releases cover security patches via watch.yml bumping
# VERSION daily, and consumers can `apk upgrade` post-deploy if they
# need fresher patches mid-release.
#
# `apk add qemu-guest-agent` is small (~3 MB) and fits comfortably.
#
# IPv6: dhcpcd ships "slaac private", which also gives the interface a
# private (RFC 7217) link-local address. On OpenStack, Neutron's port
# security only allows the MAC-derived link-local address and its
# DHCPv6 server (dnsmasq) finds the port from it: with a private one the
# router solicitations go unanswered and DHCPv6 answers "no addresses
# available". "slaac hwaddr" keeps the EUI-64 link-local address, and the
# instance gets the IPv6 address Neutron assigned to its port.
#
# We do NOT touch the bootloader: Alpine cloud images use Limine for BIOS
# and UEFI from 3.25 (extlinux or a GRUB stub before). The serial console is already wired in
# the upstream kernel cmdline; we drop our /etc/default/grub override
# rather than risk a half-applied dual-bootloader config.
# Org-wide cloud-init policy (datasource_list, disable_root, ssh_pwauth,
# mount_default_fields) is now injected by the reusable workflow via
# `templates/cloud.cfg.d/99_oic-policy.cfg` AFTER this script runs. Cloud-init
# merges the drop-in with the upstream Alpine cloud-init package's cloud.cfg,
# so we no longer maintain a full-replacement cloud.cfg here.
virt-customize -a "$QCOW2" \
  --run-command 'sed -i "s/^slaac private/slaac hwaddr/" /etc/dhcpcd.conf && grep -q "^slaac hwaddr" /etc/dhcpcd.conf' \
  --mkdir /etc/ssh/sshd_config.d \
  --copy-in "${CONFIG_DIR}/50-oic.conf:/etc/ssh/sshd_config.d/" \
  --run-command 'grep -q "^Include /etc/ssh/sshd_config.d/" /etc/ssh/sshd_config || sed -i "1i Include /etc/ssh/sshd_config.d/*.conf" /etc/ssh/sshd_config' \
  --run-command 'apk add --no-cache qemu-guest-agent' \
  --mkdir /usr/local/sbin \
  --copy-in "${CONFIG_DIR}/serial-config.sh:/usr/local/sbin/" \
  --run-command 'chmod +x /usr/local/sbin/serial-config.sh && /usr/local/sbin/serial-config.sh' \
  --run-command 'rc-update add qemu-guest-agent default' \
  --run-command 'rm -rf /var/cache/apk/* /tmp/* /var/tmp/*'

echo "[customize] done"
