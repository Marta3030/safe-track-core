-- Structural RLS regression check for all business tables in schema `public`.
-- Read-only: verifies RLS enablement, policy presence, role scoping, and absence
-- of overly permissive / tautological policies or anonymous table grants.
DO $$
DECLARE
  table_count int;
  policy_count int;
  issues text[] := ARRAY[]::text[];
  rec record;
  tautology_re constant text := '^\s*\(*\s*(true|not\s+false|1\s*=\s*1|auth\.uid\(\)\s+is\s+not\s+null|auth\.role\(\)\s*=\s*''authenticated'')\s*\)*\s*$';
  or_tautology_re constant text := '(^|\W)or\s+\(*\s*(true|not\s+false|1\s*=\s*1)\s*\)*(\W|$)';
BEGIN
  SELECT count(*) INTO table_count
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p');

  IF table_count = 0 THEN
    RAISE EXCEPTION 'Structural RLS check failed: no business tables found in schema public';
  END IF;

  SELECT count(*) INTO policy_count
  FROM pg_policies
  WHERE schemaname = 'public';

  -- 1. Every business table in public must have RLS enabled
  FOR rec IN
    SELECT c.relname AS tbl
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND NOT c.relrowsecurity
    ORDER BY c.relname
  LOOP
    issues := array_append(issues, format('RLS disabled on public.%I', rec.tbl));
  END LOOP;

  -- 2. Every business table in public must define at least one RLS policy
  FOR rec IN
    SELECT c.relname AS tbl
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND NOT EXISTS (
        SELECT 1 FROM pg_policies p
        WHERE p.schemaname = 'public' AND p.tablename = c.relname
      )
    ORDER BY c.relname
  LOOP
    issues := array_append(issues, format('No RLS policies defined on public.%I', rec.tbl));
  END LOOP;

  -- 3. No policy in public may target anon or public roles
  FOR rec IN
    SELECT tablename, policyname, cmd, roles
    FROM pg_policies
    WHERE schemaname = 'public'
      AND roles && ARRAY['anon', 'public']::name[]
    ORDER BY tablename, policyname
  LOOP
    issues := array_append(
      issues,
      format('Unexpected role scope on public.%I policy %I (%s): roles=%s',
        rec.tablename, rec.policyname, rec.cmd, rec.roles)
    );
  END LOOP;

  -- 4. No permissive policy in public may use a tautological USING or WITH CHECK
  FOR rec IN
    SELECT tablename, policyname, cmd, qual, with_check
    FROM pg_policies
    WHERE schemaname = 'public'
      AND permissive = 'PERMISSIVE'
      AND (
        lower(coalesce(qual, '')) ~ tautology_re
        OR lower(coalesce(with_check, '')) ~ tautology_re
        OR lower(coalesce(qual, '')) ~ or_tautology_re
        OR lower(coalesce(with_check, '')) ~ or_tautology_re
      )
    ORDER BY tablename, policyname
  LOOP
    issues := array_append(
      issues,
      format('Overly permissive policy on public.%I: %I (%s) USING=(%s) WITH CHECK=(%s)',
        rec.tablename, rec.policyname, rec.cmd, coalesce(rec.qual, 'null'), coalesce(rec.with_check, 'null'))
    );
  END LOOP;

  -- 5. No anonymous/PUBLIC DML grants on public business tables
  FOR rec IN
    SELECT table_name, grantee, string_agg(privilege_type, ',' ORDER BY privilege_type) AS privs
    FROM information_schema.role_table_grants
    WHERE table_schema = 'public'
      AND grantee IN ('anon', 'PUBLIC')
      AND privilege_type IN ('SELECT', 'INSERT', 'UPDATE', 'DELETE')
    GROUP BY table_name, grantee
    ORDER BY table_name, grantee
  LOOP
    issues := array_append(
      issues,
      format('Unexpected %s grant on public.%I: %s', rec.grantee, rec.table_name, rec.privs)
    );
  END LOOP;

  -- 6. Every business table must intersect its permissive policies with the active-account gate.
  FOR rec IN
    SELECT c.relname AS tbl
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
      AND NOT EXISTS (
        SELECT 1 FROM pg_policies p
        WHERE p.schemaname = 'public' AND p.tablename = c.relname
          AND p.policyname = 'require_active_account' AND p.permissive = 'RESTRICTIVE'
          AND p.cmd = 'ALL' AND p.roles = ARRAY['authenticated']::name[]
          AND p.qual ~ 'is_active_account\(\)' AND p.with_check ~ 'is_active_account\(\)'
      )
  LOOP
    issues := array_append(issues, format('Missing restrictive active-account gate on public.%I', rec.tbl));
  END LOOP;

  IF array_length(issues, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Structural RLS check failed (% issues): %',
      array_length(issues, 1),
      array_to_string(issues, '; ');
  END IF;

  RAISE NOTICE '[PASS] Structural RLS check: % public tables verified, % policies inspected, 0 issues.',
    table_count, policy_count;
END $$;