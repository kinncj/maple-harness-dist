{{/* Names. */}}
{{- define "maple.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "maple.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "maple.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Labels shared by everything; selectorLabels name one component. */}}
{{- define "maple.labels" -}}
helm.sh/chart: {{ include "maple.chart" . }}
app.kubernetes.io/name: {{ include "maple.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: maple-harness
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end -}}

{{/* (dict "ctx" $ "component" "proxy") */}}
{{- define "maple.selectorLabels" -}}
app.kubernetes.io/name: {{ include "maple.name" .ctx }}
app.kubernetes.io/instance: {{ .ctx.Release.Name }}
app.kubernetes.io/component: {{ .component }}
{{- end -}}

{{/* Labels for one component's objects: the shared ones plus the component. */}}
{{- define "maple.componentLabels" -}}
{{ include "maple.labels" .ctx }}
app.kubernetes.io/component: {{ .component }}
{{- end -}}

{{- define "maple.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "maple.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "maple.lakeServiceAccountName" -}}
{{- if .Values.lake.serviceAccount.create -}}
{{- default (printf "%s-lake" (include "maple.fullname" .)) .Values.lake.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.lake.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/* Where the lake's data files are, from lake.dataPath: local (a folder on the lake's claim), s3,
     gcs or azure (object storage; credentials from DuckDB's credential chain). */}}
{{- define "maple.lakeStore" -}}
{{- $p := lower (trim .Values.lake.dataPath) -}}
{{- if or (hasPrefix "s3://" $p) (hasPrefix "r2://" $p) -}}s3
{{- else if or (hasPrefix "gs://" $p) (hasPrefix "gcs://" $p) -}}gcs
{{- else if or (hasPrefix "az://" $p) (hasPrefix "azure://" $p) (hasPrefix "abfss://" $p) (hasPrefix "abfs://" $p) -}}azure
{{- else if contains "://" $p -}}
{{- fail (printf "lake.dataPath %q: a folder on the lake's claim, or s3://, gs:// or az:// (abfss://) object storage" .Values.lake.dataPath) -}}
{{- else if not (or (eq $p "/lake") (hasPrefix "/lake/" $p)) -}}
{{- fail (printf "lake.dataPath %q: a folder must be on the lake's claim, mounted at /lake (such as /lake/data)" .Values.lake.dataPath) -}}
{{- else -}}local
{{- end -}}
{{- end -}}

{{/* The proxy image, by digest when one is given. Without a tag: the chart's appVersion, written
     proxy-<appVersion> for a repository named maple-harness (Docker Hub, where every Maple image
     is named by a tag prefix, or a copy of it), and as is for any other (your own build). */}}
{{- define "maple.image" -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest -}}
{{- else if .Values.image.tag -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag -}}
{{- else if hasSuffix "/maple-harness" .Values.image.repository -}}
{{- printf "%s:proxy-%s" .Values.image.repository .Chart.AppVersion -}}
{{- else -}}
{{- printf "%s:%s" .Values.image.repository .Chart.AppVersion -}}
{{- end -}}
{{- end -}}

{{/* The names the proxy's Service answers to, plus allowedHosts. */}}
{{- define "maple.allowedHosts" -}}
{{- $f := include "maple.fullname" . -}}
{{- $ns := .Release.Namespace -}}
{{- $hosts := list $f (printf "%s.%s" $f $ns) (printf "%s.%s.svc" $f $ns) (printf "%s.%s.svc.%s" $f $ns .Values.clusterDomain) -}}
{{- join "," (concat $hosts .Values.allowedHosts) -}}
{{- end -}}

{{/* Where the settings of a central or redis replica come from: settings.source, or the mode's own
store when it is empty (central in mode central, redis in mode redis). Empty in disk mode. */}}
{{- define "maple.settingsSource" -}}
{{- if eq .Values.mode "central" -}}
{{- default "central" .Values.settings.source -}}
{{- else if eq .Values.mode "redis" -}}
{{- default "redis" .Values.settings.source -}}
{{- end -}}
{{- end -}}

{{/* Whether the migration Job runs: migrations.job.enabled when set (true or false); left empty, on
     whenever the migrator's Secret (migrations.job.existingSecret) is given in mode central, so
     handing the chart the second role's connection string is all the two-role setup needs. */}}
{{- define "maple.migrateJob" -}}
{{- $e := .Values.migrations.job.enabled -}}
{{- if kindIs "bool" $e -}}
{{- if $e -}}true{{- end -}}
{{- else if and (eq .Values.mode "central") .Values.migrations.job.existingSecret -}}
true
{{- end -}}
{{- end -}}

{{/* storage.migrations as the replicas get it: external with the migration Job, unless set. */}}
{{- define "maple.migrations" -}}
{{- if .Values.storage.migrations -}}
{{- .Values.storage.migrations -}}
{{- else if include "maple.migrateJob" . -}}
external
{{- end -}}
{{- end -}}

{{/* The storage settings a central or redis replica gets as MAPLE_* variables (values.yaml storage:):
     only those set. PostgreSQL's are left out in mode redis, which has none. */}}
{{- define "maple.storageEnv" -}}
{{- $st := .Values.storage -}}
{{- $pg := eq .Values.mode "central" -}}
{{- $mig := include "maple.migrations" . -}}
{{- if and $pg $mig }}
- {name: MAPLE_STORAGE_MIGRATIONS, value: {{ $mig | quote }}}
{{- end }}
{{- if and $pg $st.postgresAuth }}
- {name: MAPLE_POSTGRES_AUTH, value: {{ $st.postgresAuth | quote }}}
{{- end }}
{{- if and $pg $st.postgresPooler }}
- {name: MAPLE_POSTGRES_POOLER, value: {{ $st.postgresPooler | quote }}}
{{- end }}
{{- if and $pg $st.postgresReadReplica }}
- name: MAPLE_POSTGRES_READ_DSN
  valueFrom: {secretKeyRef: {name: {{ .Values.existingSecret | quote }}, key: storage.postgres_read_dsn}}
{{- end }}
{{- with $st.redisAuth }}
- {name: MAPLE_REDIS_AUTH, value: {{ . | quote }}}
{{- end }}
{{- with $st.awsRegion }}
- {name: MAPLE_STORAGE_AWS_REGION, value: {{ . | quote }}}
{{- end }}
{{- with $st.redisIAMCache }}
- {name: MAPLE_REDIS_IAM_CACHE, value: {{ . | quote }}}
{{- end }}
{{- if $st.redisIAMServerless }}
- {name: MAPLE_REDIS_IAM_SERVERLESS, value: "true"}
{{- end }}
{{- with $st.azureClientId }}
- {name: MAPLE_STORAGE_AZURE_CLIENT_ID, value: {{ . | quote }}}
{{- end }}
{{- with $st.redisMode }}
- {name: MAPLE_REDIS_MODE, value: {{ . | quote }}}
{{- end }}
{{- if and $pg $st.pin }}
- {name: MAPLE_STORAGE_PIN, value: {{ $st.pin | quote }}}
{{- end }}
{{- if $st.redisTLS.existingSecret }}
- {name: MAPLE_REDIS_CA_FILE, value: /run/secrets/redis-tls/ca.crt}
{{- if $st.redisTLS.clientCertificate }}
- {name: MAPLE_REDIS_CERT_FILE, value: /run/secrets/redis-tls/tls.crt}
- {name: MAPLE_REDIS_KEY_FILE, value: /run/secrets/redis-tls/tls.key}
{{- end }}
{{- end }}
{{- end -}}

{{- define "maple.migrateServiceAccountName" -}}
{{- if .Values.migrations.job.serviceAccount.create -}}
{{- default (printf "%s-migrate" (include "maple.fullname" .)) .Values.migrations.job.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.migrations.job.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/* The maintenance CronJob's identity (storage maintain): a ServiceAccount of its own, not a hook. */}}
{{- define "maple.maintainServiceAccountName" -}}
{{- if .Values.migrations.maintain.serviceAccount.create -}}
{{- default (printf "%s-maintain" (include "maple.fullname" .)) .Values.migrations.maintain.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.migrations.maintain.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{/* The environment of `storage migrate` and `storage maintain`: only the schema owner's connection
string from its own Secret, none of the proxy's. */}}
{{- define "maple.migrateEnv" -}}
{{- $st := .Values.storage -}}
- {name: MAPLE_STORAGE_MODE, value: central}
# Only the schema owner's connection string: none of the proxy's Secret is here.
- name: MAPLE_POSTGRES_MIGRATE_DSN
  valueFrom: {secretKeyRef: {name: {{ .Values.migrations.job.existingSecret | quote }}, key: {{ .Values.migrations.job.secretKey | quote }}}}
{{- with .Values.migrations.job.runtimeRole }}
- {name: MAPLE_STORAGE_RUNTIME_ROLE, value: {{ . | quote }}}
{{- end }}
{{- with $st.postgresAuth }}
- {name: MAPLE_POSTGRES_AUTH, value: {{ . | quote }}}
{{- end }}
{{- with $st.postgresPooler }}
- {name: MAPLE_POSTGRES_POOLER, value: {{ . | quote }}}
{{- end }}
{{- with $st.awsRegion }}
- {name: MAPLE_STORAGE_AWS_REGION, value: {{ . | quote }}}
{{- end }}
{{- with $st.azureClientId }}
- {name: MAPLE_STORAGE_AZURE_CLIENT_ID, value: {{ . | quote }}}
{{- end }}
{{- end -}}

{{/* Checks that stop an install with a reason instead of a pod that cannot start. */}}
{{- define "maple.validate" -}}
{{- if not (has .Values.mode (list "disk" "central" "redis")) -}}
{{- fail (printf "mode must be disk, central or redis, not %q" .Values.mode) -}}
{{- end -}}
{{- if not .Values.existingSecret -}}
{{- fail "existingSecret is required: create a Secret with at least access.proxy_tokens (kubectl create secret generic maple-proxy --from-file=access.proxy_tokens=./proxy_tokens) and set existingSecret to its name. The chart never puts tokens or passwords in values." -}}
{{- end -}}
{{- if and (eq .Values.mode "disk") (ne (int .Values.replicaCount) 1) -}}
{{- fail "mode disk keeps everything on one volume and runs one replica: set replicaCount: 1, or mode: central (or redis) for several replicas" -}}
{{- end -}}
{{- if lt (int .Values.replicaCount) 1 -}}
{{- fail "replicaCount must be at least 1" -}}
{{- end -}}
{{- $source := include "maple.settingsSource" . -}}
{{- if and (eq .Values.mode "central") (not (has $source (list "central" "file"))) -}}
{{- fail (printf "settings.source must be central or file in mode central, not %q" .Values.settings.source) -}}
{{- end -}}
{{- if eq .Values.mode "redis" -}}
{{- if has $source (list "central" "postgres") -}}
{{- fail (printf "settings.source %q keeps the settings in PostgreSQL, and mode redis has none: leave settings.source empty (the settings are kept in Redis) or set it to file" .Values.settings.source) -}}
{{- end -}}
{{- if not (has $source (list "redis" "file")) -}}
{{- fail (printf "settings.source must be redis or file in mode redis, not %q" .Values.settings.source) -}}
{{- end -}}
{{- if .Values.postgres.enabled -}}
{{- fail "mode redis keeps everything in Redis and runs no PostgreSQL: turn postgres.enabled off, or use mode: central to keep durable data in PostgreSQL (the recommendation)" -}}
{{- end -}}
{{- range .Values.extraEnv -}}
{{- if eq (toString .name) "MAPLE_POSTGRES_DSN" -}}
{{- fail "mode redis keeps everything in Redis, but extraEnv sets MAPLE_POSTGRES_DSN (the proxy refuses it): remove it, or use mode: central" -}}
{{- end -}}
{{- end -}}
{{- if regexMatch "(?m)^\\s*postgres_dsn\\s*:" .Values.config -}}
{{- fail "mode redis keeps everything in Redis, but config sets storage.postgres_dsn (the proxy refuses it): remove it, or use mode: central" -}}
{{- end -}}
{{- if .Values.persistence.data.existingClaim -}}
{{- fail "mode redis gives each replica a data volume of its own (persistence.data size and storageClass): persistence.data.existingClaim cannot serve every replica, leave it empty" -}}
{{- end -}}
{{- end -}}
{{- if and .Values.postgres.enabled (not .Values.postgres.existingSecret) -}}
{{- fail "postgres.enabled needs postgres.existingSecret: a Secret with the database password under the key password" -}}
{{- end -}}
{{- if and .Values.redis.enabled (not .Values.redis.existingSecret) -}}
{{- fail "redis.enabled needs redis.existingSecret: a Secret with the Redis password under the key password" -}}
{{- end -}}
{{- if and .Values.postgres.enabled (ne .Values.mode "central") -}}
{{- fail "the sample PostgreSQL is for mode: central" -}}
{{- end -}}
{{- if and .Values.redis.enabled (eq .Values.mode "disk") -}}
{{- fail "the sample Redis is for mode: central (memory only) or mode: redis (durable)" -}}
{{- end -}}
{{- if and .Values.mcpHub.enabled (not .Values.mcpHub.existingSecret) -}}
{{- fail "mcpHub.enabled needs mcpHub.existingSecret: the hub's own Secret (access.mcp_hub_tokens), never the proxy's" -}}
{{- end -}}
{{- if and .Values.mcpHub.enabled (eq .Values.mcpHub.existingSecret .Values.existingSecret) -}}
{{- fail "mcpHub.existingSecret must not be the proxy's Secret: the hub runs programs and must never see the database password or the storage key" -}}
{{- end -}}
{{- if and .Values.lake.enabled (ne .Values.mode "central") -}}
{{- fail "lake.enabled moves usage from the shared PostgreSQL: it needs mode: central" -}}
{{- end -}}
{{- if and .Values.lake.enabled (not .Values.lake.existingSecret) -}}
{{- fail "lake.enabled needs lake.existingSecret: a Secret with postgres_dsn for the lake jobs' own PostgreSQL role" -}}
{{- end -}}
{{- $st := .Values.storage -}}
{{- if not (has (toString $st.migrations) (list "" "auto" "external")) -}}
{{- fail (printf "storage.migrations must be auto or external, not %q" $st.migrations) -}}
{{- end -}}
{{- range $k, $v := dict "storage.postgresAuth" $st.postgresAuth "storage.redisAuth" $st.redisAuth -}}
{{- if not (has (toString $v) (list "" "password" "aws-iam" "gcp-iam" "azure-entra")) -}}
{{- fail (printf "%s must be password, aws-iam, gcp-iam or azure-entra, not %q" $k $v) -}}
{{- end -}}
{{- end -}}
{{- if not (has (toString $st.redisMode) (list "" "standalone" "cluster")) -}}
{{- fail (printf "storage.redisMode must be standalone or cluster, not %q" $st.redisMode) -}}
{{- end -}}
{{- if not (has (toString $st.postgresPooler) (list "" "session" "transaction")) -}}
{{- fail (printf "storage.postgresPooler must be session or transaction, not %q" $st.postgresPooler) -}}
{{- end -}}
{{- if and (eq .Values.mode "redis") (or $st.postgresAuth $st.postgresPooler $st.postgresReadReplica (eq (toString $st.migrations) "external") (include "maple.migrateJob" .)) -}}
{{- fail "mode redis has no PostgreSQL: storage.postgresAuth, postgresPooler, postgresReadReplica, migrations and migrations.job are for mode central" -}}
{{- end -}}
{{- if include "maple.migrateJob" . -}}
{{- if ne .Values.mode "central" -}}
{{- fail "migrations.job.enabled migrates the PostgreSQL schema: it needs mode: central" -}}
{{- end -}}
{{- if not .Values.migrations.job.existingSecret -}}
{{- fail "migrations.job.enabled needs migrations.job.existingSecret: a Secret of its own with the schema owner's connection string under migrations.job.secretKey (migrate_dsn)" -}}
{{- end -}}
{{- if eq .Values.migrations.job.existingSecret .Values.existingSecret -}}
{{- fail "migrations.job.existingSecret must not be the proxy's Secret: the schema owner's connection string must never reach the replicas" -}}
{{- end -}}
{{- if eq (toString $st.migrations) "auto" -}}
{{- fail "with migrations.job.enabled the Job migrates the schema: leave storage.migrations empty (or external), not auto" -}}
{{- end -}}
{{- if .Values.postgres.enabled -}}
{{- fail "migrations.job runs before the chart's own resources exist, so it cannot reach the sample PostgreSQL (postgres.enabled): use it with your own PostgreSQL" -}}
{{- end -}}
{{- end -}}
{{- if .Values.lake.enabled -}}
{{- $store := include "maple.lakeStore" . -}}
{{- if and (eq $store "azure") (not .Values.lake.azureStorageAccount) -}}
{{- fail "an Azure lake.dataPath needs lake.azureStorageAccount, the storage account's name" -}}
{{- end -}}
{{- range .Values.lake.installEnv -}}
{{- if or (eq (toString .name) "MAPLE_POSTGRES_DSN") .valueFrom -}}
{{- fail "lake.installEnv is the extension install step's environment, which holds no secret: move secrets to lake.extraEnv" -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- if and .Values.metrics.serviceMonitor.enabled (not .Values.metrics.serviceMonitor.tokenSecret.name) -}}
{{- fail "metrics.serviceMonitor.enabled needs metrics.serviceMonitor.tokenSecret.name: the Secret holding the metrics-scope token Prometheus sends" -}}
{{- end -}}
{{- end -}}
