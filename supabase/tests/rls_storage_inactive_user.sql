-- Storage authorization regression: a previously active account with the same
-- authenticated claims loses access immediately after persisted deactivation.
-- Fixtures represent case-evidences objects; no real files or production rows persist.
BEGIN;

DO $$
DECLARE
  org_id uuid := gen_random_uuid();
  account_id uuid := gen_random_uuid();
  case_id uuid := gen_random_uuid();
  object_id uuid := gen_random_uuid();
  control_id uuid := gen_random_uuid();
  denied_id uuid := gen_random_uuid();
  object_path text;
  claims text;
  cnt int;
  blocked boolean;
  result text;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  INSERT INTO public.organizations (id, name) VALUES (org_id, 'Storage AuthZ Test Org');
  INSERT INTO auth.users (id, email, aud, role) VALUES
    (account_id, 'storage-authz-' || account_id || '@test.local', 'authenticated', 'authenticated');
  INSERT INTO public.profiles (id, organization_id, full_name, is_active) VALUES
    (account_id, org_id, 'Storage AuthZ Test User', true)
  ON CONFLICT (id) DO UPDATE SET organization_id = EXCLUDED.organization_id,
    full_name = EXCLUDED.full_name, is_active = true;
  -- Retaining an administrator role must not bypass deactivation.
  INSERT INTO public.user_roles (user_id, role) VALUES (account_id, 'administrador');
  INSERT INTO public.cases (id, organization_id, code, title, created_by) VALUES
    (case_id, org_id, 'STO-' || substr(case_id::text, 1, 8), 'Storage authorization test case', account_id);
  object_path := org_id || '/' || case_id || '/evidence.png';
  INSERT INTO public.case_evidences (case_id, file_path, file_name, created_by) VALUES
    (case_id, object_path, 'evidence.png', account_id);
  INSERT INTO storage.objects (id, bucket_id, name) VALUES
    (object_id, 'case-evidences', object_path);

  claims := json_build_object('sub', account_id::text, 'role', 'authenticated')::text;
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', claims, true);
  SET LOCAL ROLE authenticated;

  -- Positive controls prove that table grants and case/organization paths work.
  SELECT count(*) INTO cnt FROM storage.objects WHERE id = object_id;
  results := array_append(results, format('[%s] storage.active_select: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'storage.active_select'); END IF;

  WITH uploaded AS (
    INSERT INTO storage.objects (id, bucket_id, name) VALUES
      (control_id, 'case-evidences', org_id || '/' || case_id || '/control.png') RETURNING id
  ) SELECT count(*) INTO cnt FROM uploaded;
  results := array_append(results, format('[%s] storage.active_upload: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'storage.active_upload'); END IF;

  DELETE FROM storage.objects WHERE id = control_id;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] storage.active_delete: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'storage.active_delete'); END IF;

  -- Change only persisted account status, then reuse the exact same claims.
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '{}', true);
  UPDATE public.profiles SET is_active = false WHERE id = account_id;
  PERFORM set_config('request.jwt.claims', claims, true);
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO cnt FROM storage.objects WHERE id = object_id;
  results := array_append(results, format('[%s] storage.deactivated_select: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'storage.deactivated_select'); END IF;

  blocked := false;
  BEGIN
    INSERT INTO storage.objects (id, bucket_id, name) VALUES
      (denied_id, 'case-evidences', org_id || '/' || case_id || '/denied.png');
  EXCEPTION WHEN insufficient_privilege THEN
    blocked := position('row-level security' IN lower(SQLERRM)) > 0;
  END;
  results := array_append(results, format('[%s] storage.deactivated_upload: rejected by RLS (expected true)=%s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, blocked));
  IF NOT blocked THEN failures := array_append(failures, 'storage.deactivated_upload'); END IF;

  DELETE FROM storage.objects WHERE id = object_id;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] storage.deactivated_delete: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'storage.deactivated_delete'); END IF;

  -- Privileged readback confirms the original evidence survived and no upload was stored.
  RESET ROLE;
  SELECT count(*) INTO cnt FROM storage.objects
    WHERE id = object_id AND bucket_id = 'case-evidences' AND name = object_path;
  results := array_append(results, format('[%s] storage.original_evidence_preserved: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'storage.original_evidence_preserved'); END IF;

  SELECT count(*) INTO cnt FROM storage.objects WHERE id = denied_id;
  results := array_append(results, format('[%s] storage.denied_upload_not_stored: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'storage.denied_upload_not_stored'); END IF;

  FOREACH result IN ARRAY results LOOP RAISE NOTICE '%', result; END LOOP;
  IF cardinality(results) <> 8 THEN
    RAISE EXCEPTION 'Expected 8 Storage authorization checks, but ran %', cardinality(results);
  END IF;
  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Storage authorization tests failed: %', array_to_string(failures, '; ');
  END IF;
END $$;

ROLLBACK;