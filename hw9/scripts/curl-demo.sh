#!/usr/bin/env bash
set -euo pipefail
base=${1:?Usage: curl-demo.sh http://GKE_EXTERNAL_IP}
echo "$ curl -i $base/999999.html"
curl -sS --max-time 30 -i "$base/999999.html"
printf '\n\n'
echo "$ curl -i -X PUT $base/0.html"
curl -sS --max-time 30 -i -X PUT "$base/0.html"
printf '\n\n'
for method in PUT DELETE HEAD CONNECT OPTIONS TRACE PATCH; do
  args=(-X "$method")
  if [[ $method == HEAD ]]; then args=(--head); fi
  code=$(curl -sS --max-time 30 -o /dev/null -w '%{http_code}' "${args[@]}" "$base/0.html")
  printf '%-8s %s\n' "$method" "$code"
  [[ $code == 501 ]]
done
