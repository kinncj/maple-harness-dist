-- maple-proxy in storage mode central: two PostgreSQL roles instead of one.
--
--   maple_migrator  owns the schema: `maple-proxy storage migrate` (or the Helm chart's migration Job)
--                   runs as this one, with storage.migrate_dsn (MAPLE_POSTGRES_MIGRATE_DSN).
--   maple_runtime   what the replicas run as (storage.postgres_dsn), with storage.migrations: external:
--                   it reads and writes the rows, never changes a table, and can only add to the audit
--                   log (maple_audit: INSERT and SELECT, no UPDATE or DELETE).
--
-- Run it as the database's owner (or an administrator), in the proxy's database, with psql:
--
--   psql "postgres://admin@db.example:5432/maple?sslmode=verify-full" -v ON_ERROR_STOP=1 -f maple-roles.sql
--
-- then give each role its password with psql's \password, which sends it hashed (SCRAM), so it is
-- never in a statement the server logs or in psql's history:
--
--   \password maple_migrator
--   \password maple_runtime
--
-- (-v migrator_password=... and -v runtime_password=... still set them here, as a plain ALTER ROLE:
-- that statement can land in the server's log; prefer \password.)
--
-- Run it once before the first migration (it makes the roles and their default privileges) and once
-- after it (it grants on the tables that now exist and keeps the audit log append-only); it is safe to
-- run again at any time, after an upgrade for example. Leave the passwords out for roles that sign in
-- another way: on RDS and Aurora with IAM, GRANT rds_iam TO maple_migrator, maple_runtime; on Cloud
-- SQL and Azure Database for PostgreSQL, make the IAM or Microsoft Entra roles with the provider's own
-- tools and use their names here instead.
--
-- The tables live in the schema public, as the proxy creates them, and from 4.1 the analytics data in
-- the schema maple_analytics and the proxy's own in maple_config (this script makes both). A database
-- the proxy already migrated with another role: make maple_migrator the owner of its tables first, for
-- example ALTER TABLE maple_usage OWNER TO maple_migrator; (for each table listed below), and of the
-- two schemas and everything in them (ALTER SCHEMA maple_analytics OWNER TO maple_migrator;, then
-- REASSIGN OWNED BY the old role TO maple_migrator; when that role owns nothing else).
--
-- Upgrading to 4.1 with these two roles: run this script again before `maple-proxy storage migrate`.

\set ON_ERROR_STOP on

-- The roles (kept when they exist; a password given here is set again).
SELECT 'CREATE ROLE maple_migrator LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'maple_migrator') \gexec
SELECT 'CREATE ROLE maple_runtime LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'maple_runtime') \gexec
\if :{?migrator_password}
SELECT format('ALTER ROLE maple_migrator PASSWORD %L', :'migrator_password') \gexec
\endif
\if :{?runtime_password}
SELECT format('ALTER ROLE maple_runtime PASSWORD %L', :'runtime_password') \gexec
\endif

-- The migrator creates the tables; the runtime role may only use them.
SELECT format('GRANT CONNECT ON DATABASE %I TO maple_migrator, maple_runtime', current_database()) \gexec
-- Temporary tables: the proxy makes none, and a role that can make one can put a table or function
-- of its own in front of a name a statement leaves unqualified. Nobody makes them in this database
-- (it is the proxy's own; grant TEMPORARY back to a role of yours that needs it).
SELECT format('REVOKE TEMPORARY ON DATABASE %I FROM PUBLIC, maple_migrator, maple_runtime', current_database()) \gexec
GRANT USAGE, CREATE ON SCHEMA public TO maple_migrator;
GRANT USAGE ON SCHEMA public TO maple_runtime;
REVOKE CREATE ON SCHEMA public FROM maple_runtime;
-- On PostgreSQL 14 and older every role may create in public through PUBLIC: the runtime role could
-- then make a table (maple_audit, say) before the migrator does, and own it. Nobody but the migrator
-- creates there.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

-- 4.1: the analytics data's schema (its tables partitioned by month) and the proxy's own
-- (maple_config: the move into it, the legal hold as the database knows it). Made here for the
-- migrator, which needs no right to create schemas; nobody else creates in them.
SELECT 'CREATE SCHEMA maple_analytics AUTHORIZATION maple_migrator' WHERE to_regnamespace('maple_analytics') IS NULL \gexec
SELECT 'CREATE SCHEMA maple_config AUTHORIZATION maple_migrator' WHERE to_regnamespace('maple_config') IS NULL \gexec
REVOKE ALL ON SCHEMA maple_analytics, maple_config FROM PUBLIC;
GRANT USAGE, CREATE ON SCHEMA maple_analytics, maple_config TO maple_migrator;
GRANT USAGE ON SCHEMA maple_analytics, maple_config TO maple_runtime;
REVOKE CREATE ON SCHEMA maple_analytics, maple_config FROM maple_runtime;
-- No default privileges there: the runtime role reads the analytics tables through each table,
-- never through one month's partition (a table of its own, with rights of its own). A default
-- privilege for every schema (one without IN SCHEMA) would give it rights on each new month: none.
ALTER DEFAULT PRIVILEGES FOR ROLE maple_migrator REVOKE ALL ON TABLES FROM maple_runtime;

-- Tables, views and identity sequences the migrator creates from now on (a later release's too).
ALTER DEFAULT PRIVILEGES FOR ROLE maple_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO maple_runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE maple_migrator IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO maple_runtime;

-- What exists already: run again after a migration to apply these.
DO $$
DECLARE
  t text;
  p text;
  -- Every table the migrations create, but maple_audit and maple_schema_migrations (below).
  tables text[] := ARRAY[
    'maple_usage',
    'maple_events',
    'maple_child_usage',
    'maple_budget_spend',
    'maple_budget_reservations',
    'maple_claims',
    'maple_snapshots',
    'maple_documents',
    'maple_prompt_excerpts',
    'maple_prompt_copies',
    'maple_prompt_purges',
    'maple_budget_applied',
    'maple_usage_days',
    'maple_usage_days_since',
    'maple_team_notes',
    'maple_team_claims',
    'maple_team_generations',
    'maple_team_marks',
    'maple_team_usage',
    'maple_team_usage_readers',
    'maple_team_usage_reader_keys',
    'maple_team_vectors'
  ];
  -- The analytics schema's tables, but its audit log (below).
  analytics text[] := ARRAY[
    'maple_usage',
    'maple_events',
    'maple_child_usage',
    'maple_prompt_excerpts'
  ];
  functions text[] := ARRAY[
    'maple_config.maple_hold_covers(text)',
    'maple_analytics.maple_backfill(text, integer)',
    'maple_analytics.maple_move_counts()',
    'maple_analytics.maple_partitions_drop(text, date)',
    'maple_analytics.maple_default_rows()',
    'maple_analytics.maple_months_ahead()'
  ];
BEGIN
  FOREACH t IN ARRAY tables LOOP
    IF to_regclass(format('public.%I', t)) IS NOT NULL THEN
      EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO maple_runtime', t);
      EXECUTE format('REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.%I FROM maple_runtime', t);
    END IF;
  END LOOP;
  -- The audit log only grows: the runtime role can add to it and read it, never change or remove a line.
  IF to_regclass('public.maple_audit') IS NOT NULL THEN
    REVOKE ALL ON public.maple_audit FROM maple_runtime;
    GRANT SELECT, INSERT ON public.maple_audit TO maple_runtime;
  END IF;
  -- The audit log's retention: a function that deletes only lines older than a year.
  IF to_regprocedure('public.maple_audit_prune(timestamptz, integer)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.maple_audit_prune(timestamptz, integer) FROM PUBLIC;
    GRANT EXECUTE ON FUNCTION public.maple_audit_prune(timestamptz, integer) TO maple_runtime;
  END IF;
  -- The audit log's size ceiling (storage.audit_max_mb) is the migrator's (storage maintain): never
  -- the runtime role's.
  IF to_regprocedure('public.maple_audit_trim(integer)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.maple_audit_trim(integer) FROM PUBLIC, maple_runtime;
  END IF;
  -- The analytics schema's tables, read only: in 4.1 only the migration's copy writes them. Each
  -- month's partition gives nobody anything of its own.
  FOREACH t IN ARRAY analytics || ARRAY['maple_audit'] LOOP
    IF to_regclass(format('maple_analytics.%I', t)) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON maple_analytics.%I FROM maple_runtime', t);
      EXECUTE format('GRANT SELECT ON maple_analytics.%I TO maple_runtime', t);
      FOR p IN SELECT c.relname FROM pg_inherits h JOIN pg_class c ON c.oid = h.inhrelid
               WHERE h.inhparent = format('maple_analytics.%I', t)::regclass LOOP
        EXECUTE format('REVOKE ALL ON maple_analytics.%I FROM maple_runtime, PUBLIC', p);
      END LOOP;
    END IF;
  END LOOP;
  -- The move's progress and marker, and the legal hold: set and lifted, never changed or removed.
  IF to_regclass('maple_config.maple_analytics_moves') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_analytics_moves FROM maple_runtime;
    GRANT SELECT ON maple_config.maple_analytics_moves TO maple_runtime;
    GRANT UPDATE (marker, updated_at) ON maple_config.maple_analytics_moves TO maple_runtime;
  END IF;
  -- The limits the migrator sets (the audit log's ceiling): nothing for the runtime role. The
  -- database's id, which the move's marker is signed over: read only.
  IF to_regclass('maple_config.maple_limits') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_limits FROM maple_runtime;
  END IF;
  -- The partition moves' marks and the rows a hold kept as they were before an update: the
  -- migrator's own.
  IF to_regclass('maple_config.maple_moving') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_moving FROM maple_runtime;
  END IF;
  IF to_regclass('maple_config.maple_held_prompt_versions') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_held_prompt_versions FROM maple_runtime;
  END IF;
  IF to_regclass('maple_config.maple_install') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_install FROM maple_runtime;
    GRANT SELECT ON maple_config.maple_install TO maple_runtime;
  END IF;
  IF to_regclass('maple_config.maple_legal_hold') IS NOT NULL THEN
    REVOKE ALL ON maple_config.maple_legal_hold FROM maple_runtime;
    -- A hold is set by its scopes and last day only: its id, its times and its lift are the
    -- database's (a guard sets them), never the writer's.
    GRANT SELECT ON maple_config.maple_legal_hold TO maple_runtime;
    GRANT INSERT (scopes, until) ON maple_config.maple_legal_hold TO maple_runtime;
    GRANT UPDATE (lifted_at) ON maple_config.maple_legal_hold TO maple_runtime;
    GRANT USAGE ON SEQUENCE maple_config.maple_legal_hold_id_seq TO maple_runtime;
  END IF;
  -- The functions the replicas run with the migrator's rights: the copy, its count, the hold's
  -- check, the drop of a month past the retention, and the partitions' state.
  FOREACH t IN ARRAY functions LOOP
    IF to_regprocedure(t) IS NOT NULL THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', t);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO maple_runtime', t);
    END IF;
  END LOOP;
  -- The schema's version, which a replica with storage.migrations: external checks at start.
  IF to_regclass('public.maple_schema_migrations') IS NOT NULL THEN
    REVOKE ALL ON public.maple_schema_migrations FROM maple_runtime;
    GRANT SELECT ON public.maple_schema_migrations TO maple_runtime;
  END IF;
  -- The views (maple_usage_rows, one maple_usage_rows_v<N> per usage schema version, maple_events_rows): read only.
  FOR t IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relkind = 'v'
             AND (c.relname = 'maple_usage_rows' OR c.relname LIKE 'maple\_usage\_rows\_v%' OR c.relname = 'maple_events_rows') LOOP
    EXECUTE format('REVOKE ALL ON public.%I FROM maple_runtime', t);
    EXECUTE format('GRANT SELECT ON public.%I TO maple_runtime', t);
  END LOOP;
  -- The identity sequences behind ingest_seq.
  FOR t IN SELECT s.relname FROM pg_class s JOIN pg_namespace n ON n.oid = s.relnamespace
           JOIN pg_depend d ON d.objid = s.oid AND d.deptype IN ('a', 'i')
           JOIN pg_class tb ON tb.oid = d.refobjid
           WHERE n.nspname = 'public' AND s.relkind = 'S' AND tb.relname LIKE 'maple\_%' LOOP
    EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE public.%I TO maple_runtime', t);
  END LOOP;
END
$$;
