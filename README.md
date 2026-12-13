[![License: LGPL v2.1](https://img.shields.io/badge/License-LGPL%20v2.1-blue.svg)](LICENSE)

# tfvc-scheduler — TFVC Sync Scheduler

A Docker-based service that periodically pulls changes from a TFVC repository in Azure DevOps to a local directory. The synchronization is incremental: only new changesets (those created after the last successful sync) are applied on each run.

## How It Works

1. On container startup, the script sets up (or reuses) a local workspace and maps it to the `TFVC_PATH` repository path.
2. The script tracks the number of the last applied changeset.
3. At each scheduled interval (`SYNC_INTERVAL`), it runs `tf get /version:C<last>~C<latest>` to apply only the new changesets.
4. The last changeset number is persisted between runs inside `WORKDIR`.

## Environment Variables

| Variable | Example Value | Description |
| --- | --- | --- |
| `COLLECTION` | `https://dev.azure.com/org` | Azure DevOps collection URL |
| `TFVC_PATH` | `$/MyProject/trunk` | TFVC path to synchronize |
| `ADO_USER` | `pat` | Username (for PAT-based auth, any non-empty value works) |
| `ADO_PAT` | `***` | Personal Access Token |
| `WORKSPACE` | `tfvc-sync-ws` | Name of the local workspace |
| `WORKDIR` | `/data/repo` | Working directory inside the container for the repo copy |
| `SYNC_INTERVAL` | `1800` | Sync interval in seconds (default 1800 = 30 minutes) |

## Deployment

Example `docker-compose.yml` snippet:

```yaml
services:
  tfvc_pull_scheduler:
    build: ./scheduler
    container_name: tfvc_pull_scheduler
    restart: unless-stopped
    environment:
      COLLECTION: "https://dev.azure.com/your-org"
      TFVC_PATH: "\$/YourRepo"
      ADO_USER: pat
      ADO_PAT: "<personal access token>"
      WORKSPACE: "tfvc-sync-ws"
      WORKDIR: "/data/repo"
      SYNC_INTERVAL: "1800"
    volumes:
      - tfvc-data:/data

volumes:
  tfvc-data:
