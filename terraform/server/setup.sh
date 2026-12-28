#!/usr/bin/env bash
# Sets the server up. Runs once, the first time it starts.
# To see what it did: sudo cat /var/log/cloud-init-output.log
set -euxo pipefail
source /opt/river-levels/.env

COMPOSE_VERSION=v5.8.1
COMPOSE_SHA256=e169103deb35aa6633a78eca0a2a0658275d573dd689a33c839c71badfa00cce

# The data disk is plugged in shortly after the server starts.
disk=/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${DATA_VOLUME_ID/-/}
for _ in {1..120}; do
  [ -e "$disk" ] && break
  sleep 5
done

# Format the disk only if it has never been used. blkid says 2 when it finds nothing on it,
# and mkfs also refuses to format a disk that has something on it.
found=0
blkid -p "$disk" || found=$?
if [ "$found" -eq 2 ]; then
  mkfs.xfs -L river-levels "$disk"
fi

# growfs makes use of the extra space, at the next restart, if the disk is made bigger.
mkdir -p /data
echo "LABEL=river-levels /data xfs defaults,nofail,x-systemd.growfs 0 2" >> /etc/fstab
systemctl daemon-reload
mount /data

# Spare memory on disk, for a short-lived peak.
dd if=/dev/zero of=/swapfile bs=1M count=1024
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo "/swapfile none swap defaults 0 0" >> /etc/fstab

dnf install -y docker amazon-ecr-credential-helper

plugins=/usr/local/lib/docker/cli-plugins
mkdir -p "$plugins"
curl -fsSL --retry 5 -o "$plugins/docker-compose" \
  "https://github.com/docker/compose/releases/download/$COMPOSE_VERSION/docker-compose-linux-aarch64"
echo "$COMPOSE_SHA256  $plugins/docker-compose" | sha256sum -c
chmod +x "$plugins/docker-compose"

systemctl restart systemd-journald
systemctl enable --now docker
systemctl enable river-levels.service
systemctl start --no-block river-levels.service
