FROM python:3.12-slim-bookworm
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
USER 65532:65532
EXPOSE 8080
CMD ["gunicorn","--bind=0.0.0.0:8080","--no-control-socket","--workers=2","--threads=4","--access-logfile=-","app:app"]
