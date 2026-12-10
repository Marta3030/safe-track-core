-- Positive Storage authorization regression for all existing active account roles.
-- Metadata fixtures only; no actual files, policy changes or persistent rows.
BEGIN;

DO $$
DECLARE
  org_id uuid := gen_random_uuid();
  account_id uuid;
  case_id uuid;
  existing_id uuid;
  uploaded_id uuid;
  account_role public.app_role;
  cnt int;
  label text;
  result text;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  INSERT INTO public.organizations (id, name) VALUES (org_id, 'Storage Active Account Test Org');
  FOREACH account_role IN ARRAY ARRAY['administrador', 'prevencionista', 'supervisor', 'auditor']::public.app_role[] LOOP
    account_id := gen_random_uuid();
    case_id := gen_random_uuid();
    existing_id := gen_random_uuid();
    uploaded_id := gen_random_uuid();
    INSERT INTO auth.users (id, email, aud, role) VALUES
      (account_id, 'storage-active-' || account_id || '@test.local', 'authenticated', 'authenticated');
    INSERT INTO public.profiles (id, organization_id, full_name, is_active) VALUES
      (account_id, org_id, 'Storage Active ' || account_role, true)
    ON CONFLICT (id) DO UPDATE SET organization_id = EXCLUDED.organization_id,
      full_name = EXCLUDED.full_name, is_active = true;
    INSERT INTO public.user_roles (user_id, role) VALUES (account_id, account_role);
    INSERT INTO public.cases (id, organization_id, code, title, created_by) VALUES
      (case_id, org_id, 'STA-' || substr(case_id::text, 1, 8), 'Storage active account case', account_id);
    INSERT INTO public.case_evidences (case_id, file_path, file_name, created_by) VALUES
      (case_id, org_id || '/' || case_id || '/existing.png', 'existing.png', account_id);
    INSERT INTO storage.objects (id, bucket_id, name) VALUES
      (existing_id, 'case-evidences', org_id || '/' || case_id || '/existing.png');

    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', account_id::text, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;

    label := 'storage.active.' || account_role || '.own_select';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = existing_id;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.active.' || account_role || '.own_upload';
    WITH uploaded AS (
      INSERT INTO storage.objects (id, bucket_id, name) VALUES
        (uploaded_id, 'case-evidences', org_id || '/' || case_id || '/uploaded.png') RETURNING id
    ) SELECT count(*) INTO cnt FROM uploaded;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.active.' || account_role || '.uploaded_evidence_readable';
    SELECT count(*) INTO cnt FROM storage.objects
      WHERE id = uploaded_id AND bucket_id = 'case-evidences'
        AND name = org_id || '/' || case_id || '/uploaded.png';
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.active.' || account_role || '.own_delete';
    DELETE FROM storage.objects WHERE id = uploaded_id;
    GET DIAGNOSTICS cnt = ROW_COUNT;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.active.' || account_role || '.deleted_evidence_not_readable';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = uploaded_id;
    results := array_append(results, format('[%s] %s: rows=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 0 THEN failures := array_append(failures, label); END IF;

    RESET ROLE;
    label := 'storage.active.' || account_role || '.deletion_confirmed_privileged';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = uploaded_id;
    results := array_append(results, format('[%s] %s: rows=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 0 THEN failures := array_append(failures, label); END IF;
  END LOOP;

  FOREACH result IN ARRAY results LOOP RAISE NOTICE '%', result; END LOOP;
  IF cardinality(results) <> 24 THEN
    RAISE EXCEPTION 'Expected 24 active-account Storage checks, but ran %', cardinality(results);
  END IF;
  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Active-account Storage tests failed: %', array_to_string(failures, '; ');
  END IF;
END $$;

ROLLBACK;