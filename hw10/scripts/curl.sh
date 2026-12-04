#!/usr/bin/env bash
# Runs on the listener, against the load balancer. Print headers and error bodies.
set -euo pipefail
ip=${1:?Usage: curl.sh LOAD_BALANCER_IP}
root="http://$ip:8080"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
demo() {
  local method=$1 path=$2 expect=$3 country=$4
  shift 4
  local args=(-sS --max-time 8 -D "$work/headers" -o "$work/body" -w '%{http_code}'
    -H "X-country: $country" -H 'X-client-IP: 192.0.2.10' -H 'X-gender: Female'
    -H 'X-age: 25-34' -H 'X-income: 60k-80k' -H 'X-time: 18:30')
  if [[ $method == HEAD ]]; then args+=(--head); else args+=(-X "$method"); fi
  printf '$ curl'
  printf ' %q' "${args[@]}" "$@" "$root$path"
  printf '\n'
  status=$(curl "${args[@]}" "$@" "$root$path")
  awk '/^HTTP|^[Xx]-(Backend|Server-Zone)|^[Cc]ontent-[Ll]ength/ {sub(/\r$/,"");print}' "$work/headers"
  if [[ $status != 200 && $method != HEAD ]]; then cat "$work/body"; echo; fi
  if [[ $status == 200 ]]; then sha256sum "$work/body"; fi
  [[ $status == "$expect" ]]
}
demo GET /0.html 200 Canada
demo POST / 200 Canada -H 'Content-Type: application/json' --data '{"file":"0.html"}'
demo GET /999999.html 404 Canada
for method in PUT DELETE HEAD CONNECT OPTIONS TRACE PATCH; do demo "$method" /0.html 501 Canada; done
demo GET /0.html 400 Iran
