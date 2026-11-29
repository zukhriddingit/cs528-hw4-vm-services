#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

METADATA="http://metadata.google.internal/computeMetadata/v1/instance/attributes"
get_meta() { curl -fsS --retry 10 --retry-delay 2 -H 'Metadata-Flavor: Google' "$METADATA/$1"; }

mkdir -p /opt/hw9/reporter
get_meta reporter-code > /opt/hw9/reporter/main.py
get_meta reporter-requirements > /opt/hw9/reporter/requirements.txt
PROJECT_ID=$(get_meta project-id)
SUBSCRIPTION_ID=$(get_meta subscription-id)

apt-get update -y
apt-get install -y --no-install-recommends python3-venv python3-pip ca-certificates
python3 -m venv /opt/hw9/reporter/.venv
/opt/hw9/reporter/.venv/bin/pip install --no-cache-dir -r /opt/hw9/reporter/requirements.txt

cat > /etc/hw9-reporter.env <<EOF
PROJECT_ID=$PROJECT_ID
SUBSCRIPTION_ID=$SUBSCRIPTION_ID
EOF

cat > /etc/systemd/system/hw9-reporter.service <<'EOF'
[Unit]
Description=CS528 HW9 Forbidden Country Pub/Sub Reporter
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=www-data
Group=www-data
WorkingDirectory=/opt/hw9/reporter
EnvironmentFile=/etc/hw9-reporter.env
ExecStart=/opt/hw9/reporter/.venv/bin/python -u main.py
Restart=always
RestartSec=3
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable hw9-reporter
systemctl restart hw9-reporter
