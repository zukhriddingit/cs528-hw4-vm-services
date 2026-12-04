#!/usr/bin/env python3
"""Probe over fresh TCP connections from the listener, timing VM stop and backend health."""
import csv
import http.client
import json
import os
import socket
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path
from health import PROJECT, REGION, states

OUT = Path("evidence")
SURVIVOR = "hw10-web-b"
TARGET = "hw10-web-a"
PORT = 19410


def utc():
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def probe(phase, origin):
    started = time.monotonic()
    row = dict(phase=phase, utc=utc(), start_s=round(started-origin, 3), status="", backend="", error="")
    conn = http.client.HTTPConnection("127.0.0.1", PORT, timeout=2)
    try:
        conn.request("GET", "/0.html", headers={"X-country": "Canada", "X-gender": "Female",
                     "X-age": "25-34", "X-income": "60k-80k", "X-time": "18:31",
                     "X-client-IP": "192.0.2.11", "Connection": "close"})
        response = conn.getresponse()
        row.update(status=response.status, backend=response.getheader("X-Backend", ""))
        response.read()
    except (OSError, http.client.HTTPException) as err:
        row["error"] = type(err).__name__ + ": " + str(err)
    finally:
        conn.close()
    row["end_s"] = round(time.monotonic()-origin, 3)
    return row


def measure():
    before = states()
    if before != {TARGET: "HEALTHY", SURVIVOR: "HEALTHY"}:
        raise SystemExit(f"Expected both backends healthy before stop: {before}")
    seen = set()
    with (OUT/"failover.csv").open("w", newline="") as output:
        keys = ["phase","utc","start_s","end_s","status","backend","error"]
        writer = csv.DictWriter(output, fieldnames=keys)
        writer.writeheader()
        origin = time.monotonic()
        for _ in range(18):
            row = probe("baseline", origin)
            writer.writerow(row)
            if row["status"] == 200:
                seen.add(row["backend"])
            if seen == {TARGET, SURVIVOR}:
                break
        if seen != {TARGET, SURVIVOR}:
            raise RuntimeError(f"Could not observe both backend identities: {seen}")
        stop_time = utc()
        origin = time.monotonic()
        stop = subprocess.Popen(["gcloud","compute","instances","stop",TARGET,"--zone",REGION+"-a",
                                 "--project",PROJECT,"--async","--quiet"])
        rows, health_samples = [], []
        confirmed = None
        verified_at = None
        with ThreadPoolExecutor(max_workers=1) as executor:
            check = executor.submit(states)
            next_poll = 0
            for attempt in range(55):
                time.sleep(max(0, origin + 2*attempt - time.monotonic()))
                row = probe("post-stop", origin)
                writer.writerow(row)
                output.flush()
                rows.append(row)
                elapsed = time.monotonic()-origin
                if check is not None and check.done():
                    state = check.result()
                    health_samples.append({"elapsed_s":round(elapsed,3),"state":state})
                    if state.get(SURVIVOR)=="HEALTHY" and state.get(TARGET)!="HEALTHY" and confirmed is None:
                        confirmed = elapsed
                    check = None
                    next_poll = elapsed+2
                if check is None and elapsed >= next_poll:
                    check = executor.submit(states)
                if confirmed is not None and len(rows)>=3 and all(
                    r["start_s"]>=confirmed and r["status"]==200 and r["backend"]==SURVIVOR
                    and not r["error"] for r in rows[-3:]):
                    verified_at = rows[-1]["end_s"]
                    break
        if stop.wait() != 0:
            raise RuntimeError("VM stop request failed")
    final_run = []
    for row in reversed(rows):
        if row["status"]!=200 or row["backend"]!=SURVIVOR or row["error"]:
            break
        final_run.append(row)
    stable = final_run[-1]["end_s"] if final_run else None
    summary = {"stop_requested_utc":stop_time,"stop_target":TARGET,"survivor":SURVIVOR,
               "target_seconds":60,"initial_health":before,"health_samples":health_samples,
               "consecutive_survivor_first_response_s":stable,
               "exclusive_health_observed_s":round(confirmed,3) if confirmed is not None else None,
               "three_survivor_responses_confirmed_s":verified_at,
               "post_stop_attempts":len(rows),"final_uninterrupted_survivor_responses":len(final_run),
               "failed_attempts":sum(r["status"]!=200 or bool(r["error"]) for r in rows),
               "timeouts":sum("timed out" in r["error"].lower() for r in rows)}
    (OUT/"failover-summary.json").write_text(json.dumps(summary,indent=2)+"\n")
    print(json.dumps(summary,indent=2))
    if verified_at is None:
        raise SystemExit("Could not verify failover in the observation window")


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    lb = subprocess.check_output(["terraform","output","-raw","lb_ip"],text=True).strip()
    args = ["gcloud","compute","ssh","hw10-listener","--project",PROJECT,"--zone",REGION+"-a",
            "--tunnel-through-iap","--quiet","--","-N","-o","ExitOnForwardFailure=yes",
            "-L",f"127.0.0.1:{PORT}:{lb}:8080"]
    # A separate process group keeps gcloud's SSH child within this tunnel's lifecycle.
    import signal
    tunnel = subprocess.Popen(args, start_new_session=True)
    try:
        for _ in range(60):
            if tunnel.poll() is not None:
                raise RuntimeError("SSH forwarding failed")
            try:
                with socket.create_connection(("127.0.0.1",PORT),timeout=.3):
                    break
            except OSError:
                time.sleep(.5)
        else:
            raise RuntimeError("SSH forwarding did not become ready")
        measure()
    finally:
        if tunnel.poll() is None:
            os.killpg(tunnel.pid,signal.SIGTERM)
        tunnel.wait()
