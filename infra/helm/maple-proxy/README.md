# maple-proxy Helm chart

maple-proxy on Kubernetes, the same setups as the Kustomize samples in `../../config`:

| Values | Kustomize sample | What runs |
| --- | --- | --- |
| `mode: disk` (the default) | `config/single` | One replica, everything it keeps on a PersistentVolumeClaim; settings edited on the setup page. |
| `mode: central`, `settings.source: central` | `config/ha-shared` (recommended for several replicas) | Several replicas sharing PostgreSQL and Redis; settings kept in PostgreSQL, `config` copied in once. |
| `mode: central`, `settings.source: file` | `config/ha` | The same, with `config` as the settings every replica runs (read-only on the setup page). |
| `mode: redis` | `config/ha-redis` | Several replicas sharing one durable Redis and no PostgreSQL; settings kept in Redis (or `settings.source: file`). Each replica keeps a small claim of its own; `redis.enabled` runs the durable sample Redis (append-only file, `noeviction`, a claim). |
| `lake.enabled: true` | `config/ha-lake` | Adds the hourly and daily usage lake jobs, as a service account of their own (`lake.serviceAccount`). `lake.dataPath` is a folder on the lake's claim or `s3://`, `gs://` or `az://` (`abfss://`) object storage; the chart runs the SQL for that one. |
| `migrations.job.existingSecret` | | A Job that migrates the PostgreSQL schema before each install and upgrade, with the schema owner's connection string from this Secret of its own; on by default in central mode once the Secret is named (`migrations.job.enabled: false` turns it off); the replicas then only check the schema. Sample roles: `sql/maple-roles.sql` in the samples. With it, a daily CronJob runs `storage maintain` with the same Secret and a service account of its own (`migrations.maintain`: `schedule`, `serviceAccount`, `enabled`). |
| `storage.*` | | How the replicas reach managed PostgreSQL and Redis: IAM or Microsoft Entra sign-in, a read replica, Redis Cluster, your own certificate authority and client certificate, PgBouncer in transaction mode. |
| `mcpHub.enabled: true` | `manifest/maple-mcp-hub` | Adds the MCP hub as its own single replica, with its own Secret. |
| `metrics.serviceMonitor.enabled: true` | `config/metrics` | A ServiceMonitor for the Prometheus Operator. |
| `serviceAccount.annotations` | `config/cloud-identity/*` | Workload identity on EKS, GKE or AKS for the replicas; `lake.serviceAccount.annotations` and `migrations.job.serviceAccount.annotations` for the lake jobs and the migration Job. |

The chart never holds a secret: tokens, passwords, DSNs and the storage key live in Secrets you create, named
by `existingSecret` (and `postgres.existingSecret`, `redis.existingSecret`, `mcpHub.existingSecret`,
`lake.existingSecret`, `migrations.job.existingSecret`, `storage.redisTLS.existingSecret`). An install without them
stops with the reason. The `values.yaml` file lists every setting with what it does. Every image the chart runs
besides the proxy's own is pinned by digest.

```sh
kubectl create namespace maple
printf 'laptop=%s\n' "$(openssl rand -hex 24)" > proxy_tokens
kubectl -n maple create secret generic maple-proxy --from-file=access.proxy_tokens=./proxy_tokens
helm install maple-proxy oci://registry-1.docker.io/kinncj/maple-proxy --version 3.0.1 \
  -n maple --set existingSecret=maple-proxy
```

The `ci/` folder holds the values the chart is checked with. The Kubernetes page of the documentation walks through
every setup, upgrades and backups.
