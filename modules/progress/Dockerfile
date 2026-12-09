FROM python:3.12-alpine
WORKDIR /app
COPY progress_core.py /app/progress_core.py
COPY server/ /app/server/
ENV EUREKA_PROGRESS_DIR=/data \
    EUREKA_PROGRESS_HOST=0.0.0.0 \
    EUREKA_PROGRESS_PORT=47821 \
    PYTHONUNBUFFERED=1
USER nobody
EXPOSE 47821
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:47821/api/health || exit 1
CMD ["python", "/app/server/server.py"]
