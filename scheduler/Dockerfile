FROM dockerhub.timeweb.cloud/library/debian:bookworm-slim

RUN apt-get update && \
    apt-get -y upgrade && \
    apt-get install -y --no-install-recommends \
    bash ca-certificates curl jq unzip && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY sync.sh /app/sync.sh
RUN chmod +x /app/sync.sh

CMD ["sh", "-c", "while true; do /app/run.sh; sleep ${SYNC_INTERVAL:-1800}; done"]
