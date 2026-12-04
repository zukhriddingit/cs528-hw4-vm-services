#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
meta() { curl -fsS --retry 8 -H 'Metadata-Flavor: Google' "http://metadata.google.internal/computeMetadata/v1/instance/$1"; }
attr() { meta "attributes/$1"; }
install -d -m 755 /opt/hw10 /etc/hw10
cd /opt/hw10
role=$(attr app-role)
bucket=$(attr code-bucket)
project=$(attr project-id)
token() { meta service-accounts/default/token | python3 -c 'import json,sys;print(json.load(sys.stdin)["access_token"])'; }
fetch() { curl -fsS --retry 10 --retry-all-errors -H "Authorization: Bearer $(token)" "$1"; }
if [[ "$role" == web ]]; then
  files=(web.py database.py schema.sql web-requirements.txt)
else
  files=(listener.py listener-requirements.txt)
fi
for file in "${files[@]}"; do
  fetch "https://storage.googleapis.com/storage/v1/b/$bucket/o/$file?alt=media" > "$file"
done
apt-get -o DPkg::Lock::Timeout=180 update -qq
apt-get -o DPkg::Lock::Timeout=180 install -y python3-venv python3-certifi
python3 -m venv venv
venv/bin/pip install --disable-pip-version-check -r "$role-requirements.txt"
echo "PROJECT_ID=$project" > /etc/hw10/app.env
pre=
if [[ "$role" == web ]]; then
  zone=$(meta zone)
  cat >> /etc/hw10/app.env <<VARS
ZONE=${zone##*/}
SQL_INSTANCE=$(attr sql-instance)
DB_NAME=$(attr db-name)
DB_USER=$(attr db-user)
BUCKET_NAME=$(attr bucket-name)
TOPIC_ID=$(attr topic-id)
VARS
  install -o root -g www-data -m 640 /dev/null /etc/hw10/db-password
  fetch "https://secretmanager.googleapis.com/v1/$(attr secret-version):access" |
    python3 -c 'import json,base64,sys;sys.stdout.buffer.write(base64.b64decode(json.load(sys.stdin)["payload"]["data"]))' > /etc/hw10/db-password
  pre="ExecStartPre=/opt/hw10/venv/bin/python database.py init"
  run="/opt/hw10/venv/bin/gunicorn --bind 0.0.0.0:8080 --workers 1 --threads 4 --access-logfile - web:app"
else
  echo "SUBSCRIPTION_ID=$(attr subscription-id)" >> /etc/hw10/app.env
  run="/opt/hw10/venv/bin/python -u listener.py"
fi
cat > /etc/systemd/system/hw10-$role.service <<UNIT
[Unit]
Description=HW10 $role
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0
[Service]
WorkingDirectory=/opt/hw10
User=www-data
EnvironmentFile=/etc/hw10/app.env
$pre
ExecStart=$run
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable hw10-$role
systemctl restart hw10-$role
