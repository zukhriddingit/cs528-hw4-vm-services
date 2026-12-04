#!/usr/bin/env python3
"""Reconcile the saved course run, curl statuses, HW5 tables and denial notifications."""
import json
import re
from collections import Counter
from pathlib import Path

evidence = Path("evidence")


def load(name):
    return json.loads((evidence / name).read_text())


def verify():
    db = load("db-before-failover.json")
    rows = db["requests"]
    errors = db["failed_requests"]
    assert len(rows) == 26, f"Expected 15 client and 11 curl rows, found {len(rows)}"
    client = (evidence / "client.txt").read_text()
    client_status = [int(code) for code in re.findall(r"^([1-5]\d\d) [A-Za-z]", client, re.M)]
    assert client_status == [r["status_code"] for r in rows[:15]]
    assert all(r["requested_file"] != "health" for r in rows)
    assert [r["status_code"] for r in rows[15:]] == [200,200,404,*([501]*7),400]
    curl = (evidence / "curl.txt").read_text()
    assert [int(code) for code in re.findall(r"^HTTP/\S+ (\d+)",curl,re.M)] == [r["status_code"] for r in rows[15:]]
    sums = re.findall(r"^([0-9a-f]{64})\s",curl,re.M)
    assert len(sums)==2 and sums[0]==sums[1]
    assert Counter((r["status_code"], r["requested_file"], r["received_at"]) for r in rows if r["status_code"]!=200) == Counter(
        (r["error_code"],r["requested_file"],r["request_time"]) for r in errors)
    expected = {400:"CRITICAL",404:"WARNING",501:"ERROR"}
    assert Counter((expected[r["status_code"]],r["http_method"],r["backend"]) for r in rows if r["status_code"]!=200) == Counter(
        (log["severity"],log["jsonPayload"]["http_method"],log["jsonPayload"]["backend"]) for log in load("cloud-logs.json"))
    stdout = (evidence / "listener.txt").read_text()
    for r in rows:
        if r["is_banned"]:
            assert f"forbidden request from {r['country']} method={r['http_method']}" in stdout
    final = load("db-final.json")
    assert final["requests"][:len(rows)] == rows
    assert all(r["requested_file"]!="health" for r in final["requests"])
    assert Counter((r["status_code"],r["requested_file"],r["received_at"]) for r in final["requests"] if r["status_code"]!=200) == Counter(
        (r["error_code"],r["requested_file"],r["request_time"]) for r in final["failed_requests"])
    print(f"Verified {len(rows)} smoke rows, {len(errors)} matching errors, and {len(final['requests'])} final rows.")


if __name__ == "__main__":
    verify()
