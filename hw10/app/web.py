"""HW10 file service using the request semantics and fields from HW4 and HW5."""
import ipaddress
import json
import os
import re
import socket
from datetime import datetime, time as clock_time, timezone
from flask import Flask, Response, request
from google.api_core.exceptions import NotFound
from google.cloud import logging as cloud_logging, pubsub_v1, storage
from sqlalchemy import text
from database import database_engine

app = Flask(__name__)
PROJECT_ID = os.environ["PROJECT_ID"]
BUCKET_NAME = os.environ["BUCKET_NAME"]
TOPIC_ID = os.environ["TOPIC_ID"]
BACKEND = socket.gethostname().split(".")[0]
ZONE = os.environ["ZONE"]

FORBIDDEN_COUNTRIES = {
    "north korea", "iran", "cuba", "myanmar", "iraq",
    "libya", "sudan", "zimbabwe", "syria",
}
SUPPORTED_METHODS = [
    "GET", "POST", "PUT", "DELETE", "HEAD", "CONNECT", "OPTIONS", "TRACE", "PATCH"
]

_storage_client = None
_publisher = None
_log_writer = None

def storage_client():
    global _storage_client
    if _storage_client is None:
        _storage_client = storage.Client(project=PROJECT_ID)
    return _storage_client


def publisher():
    global _publisher
    if _publisher is None:
        _publisher = pubsub_v1.PublisherClient()
    return _publisher


def log_writer():
    global _log_writer
    if _log_writer is None:
        _log_writer = cloud_logging.Client(project=PROJECT_ID).logger("hw10-web")
    return _log_writer


def log_event(severity, kind, message, **details):
    payload = {
        "event_type": kind,
        "message": message,
        "http_method": request.method,
        "request_path": request.path,
        "backend": BACKEND,
        **details,
    }
    try:
        log_writer().log_struct(payload, severity=severity)
    except Exception:
        app.logger.exception("Could not send structured log to Cloud Logging")


def parse_time_header(raw):
    """Interpret X-time as an ISO datetime, Unix epoch, HH:MM[:SS], or 0-23 hour.

    Keep TIMESTAMP WITHOUT TIME ZONE values in UTC. Missing/invalid headers
    remain NULL; received_at records the real request receipt time.
    """
    if not raw:
        return None
    value = raw.strip()
    try:
        if re.fullmatch(r"\d{10}(?:\.\d+)?", value):
            return datetime.fromtimestamp(float(value), tz=timezone.utc).replace(tzinfo=None)
        if re.fullmatch(r"\d{1,2}", value) and 0 <= int(value) <= 23:
            today = datetime.now(timezone.utc).date()
            return datetime.combine(today, clock_time(hour=int(value)))
        if re.fullmatch(r"\d{1,2}:\d{2}(?::\d{2})?", value):
            today = datetime.now(timezone.utc).date()
            return datetime.combine(today, clock_time.fromisoformat(value))
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if result.tzinfo is not None:
            result = result.astimezone(timezone.utc).replace(tzinfo=None)
        return result
    except (OverflowError, ValueError):
        return None


def parse_client_ip(raw):
    if not raw:
        return None
    try:
        return str(ipaddress.ip_address(raw.strip()))
    except ValueError:
        return None


def send_forbidden_message(country):
    payload = {
        "country": country,
        "backend": BACKEND,
        "method": request.method,
        "path": request.path,
        "message": f"Permission denied for requests from {country}",
    }
    data = json.dumps(payload).encode("utf-8")
    publisher().publish(
        publisher().topic_path(PROJECT_ID, TOPIC_ID), data=data
    ).result(timeout=10)



def serve(filename, banned, country, malformed):
    if banned:
        message = f"Permission denied for requests from {country}"
        log_event("CRITICAL", "FORBIDDEN_COUNTRY", message, country=country)
        send_forbidden_message(country)
        return message, 400
    if request.method not in {"GET", "POST"}:
        message = f"HTTP method {request.method} is not implemented"
        log_event("ERROR", "501_NOT_IMPLEMENTED", message)
        return message, 501
    if malformed:
        return "POST body must contain a 'file' string", 400
    if re.fullmatch(r"[0-9]+\.html", filename):
        try:
            data = storage_client().bucket(BUCKET_NAME).blob(f"pages/{filename}").download_as_bytes()
            return data, 200
        except NotFound:
            pass
    message = f"File {filename} does not exist"
    log_event("WARNING", "404_NOT_FOUND", message, filename=filename)
    return message, 404


@app.route("/", defaults={"filename": ""}, methods=SUPPORTED_METHODS, provide_automatic_options=False)
@app.route("/<path:filename>", methods=SUPPORTED_METHODS, provide_automatic_options=False)
def handle_request(filename):
    if filename == "health" and request.method == "GET":
        return Response("ok\n", mimetype="text/plain")
    headers = request.headers
    country = headers.get("X-country", "").strip()
    banned = country.casefold() in FORBIDDEN_COUNTRIES
    malformed = False
    if request.method == "POST":
        payload = request.get_json(silent=True)
        if isinstance(payload, dict) and isinstance(payload.get("file"), str):
            filename = payload["file"]
        else:
            malformed = True
    received = datetime.now(timezone.utc)
    try:
        body, status = serve(filename, banned, country, malformed)
    except Exception:
        app.logger.exception("Cloud request failed")
        body, status = "Service temporarily unavailable", 503
    fields = {
        "country": country or None, "ip": parse_client_ip(headers.get("X-client-IP") or request.remote_addr),
        "gender": headers.get("X-gender"), "age": headers.get("X-age"), "income": headers.get("X-income"),
        "banned": banned, "time": parse_time_header(headers.get("X-time")), "received": received,
        "file": filename, "status": status, "method": request.method, "backend": BACKEND,
    }
    with database_engine().begin() as conn:
        conn.execute(text("""
          INSERT INTO requests(country, client_ip, gender, age, income, is_banned, time_of_day,
            received_at, requested_file, status_code, http_method, backend)
          VALUES (:country, CAST(:ip AS INET), :gender, :age, :income, :banned, :time,
            :received, :file, :status, :method, :backend)
        """), fields)
        if status != 200:
            conn.execute(text("""INSERT INTO failed_requests(request_time, requested_file, error_code)
                                 VALUES (:received, :file, :status)"""), fields)
    return Response(body, status=status, mimetype="text/html" if status == 200 else "text/plain",
                    headers={"X-Backend": BACKEND, "X-Server-Zone": ZONE})
