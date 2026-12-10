-- Storage RLS regression, in both directions between active administrators.
-- Test metadata only: no actual uploads, policy changes or persistent fixtures.
BEGIN;

DO $$
DECLARE
  org_a uuid := gen_random_uuid();
  org_b uuid := gen_random_uuid();
  user_a uuid := gen_random_uuid();
  user_b uuid := gen_random_uuid();
  case_a uuid := gen_random_uuid();
  case_b uuid := gen_random_uuid();
  object_a uuid := gen_random_uuid();
  object_b uuid := gen_random_uuid();
  actor record;
  control_id uuid;
  denied_id uuid;
  target_path text;
  label text;
  cnt int;
  blocked boolean;
  result text;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  INSERT INTO public.organizations (id, name) VALUES
    (org_a, 'Storage Cross Org A'), (org_b, 'Storage Cross Org B');
  INSERT INTO auth.users (id, email, aud, role) VALUES
    (user_a, 'storage-cross-a-' || user_a || '@test.local', 'authenticated', 'authenticated'),
    (user_b, 'storage-cross-b-' || user_b || '@test.local', 'authenticated', 'authenticated');
  INSERT INTO public.profiles (id, organization_id, full_name, is_active) VALUES
    (user_a, org_a, 'Storage Active Admin A', true),
    (user_b, org_b, 'Storage Active Admin B', true)
  ON CONFLICT (id) DO UPDATE SET organization_id = EXCLUDED.organization_id,
    full_name = EXCLUDED.full_name, is_active = true;
  INSERT INTO public.user_roles (user_id, role) VALUES
    (user_a, 'administrador'), (user_b, 'administrador');
  INSERT INTO public.cases (id, organization_id, code, title, created_by) VALUES
    (case_a, org_a, 'SCA-' || substr(case_a::text, 1, 8), 'Storage Case A', user_a),
    (case_b, org_b, 'SCB-' || substr(case_b::text, 1, 8), 'Storage Case B', user_b);
  INSERT INTO public.case_evidences (case_id, file_path, file_name, created_by) VALUES
    (case_a, org_a || '/' || case_a || '/evidence.png', 'evidence.png', user_a),
    (case_b, org_b || '/' || case_b || '/evidence.png', 'evidence.png', user_b);
  INSERT INTO storage.objects (id, bucket_id, name) VALUES
    (object_a, 'case-evidences', org_a || '/' || case_a || '/evidence.png'),
    (object_b, 'case-evidences', org_b || '/' || case_b || '/evidence.png');

  FOR actor IN SELECT * FROM (VALUES
    ('A_to_B', user_a, org_a, case_a, object_a, org_b, case_b, object_b),
    ('B_to_A', user_b, org_b, case_b, object_b, org_a, case_a, object_a)
  ) AS fixtures(direction, user_id, own_org, own_case, own_object, other_org, other_case, other_object)
  LOOP
    control_id := gen_random_uuid();
    denied_id := gen_random_uuid();
    target_path := actor.other_org || '/' || actor.other_case || '/evidence.png';
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', actor.user_id::text, 'role', 'authenticated')::text, true);
    SET LOCAL ROLE authenticated;

    -- Positive controls prevent missing grants or inactive accounts from passing.
    label := 'storage.' || actor.direction || '.own_select';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = actor.own_object;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.own_upload';
    WITH uploaded AS (
      INSERT INTO storage.objects (id, bucket_id, name) VALUES
        (control_id, 'case-evidences', actor.own_org || '/' || actor.own_case || '/control.png') RETURNING id
    ) SELECT count(*) INTO cnt FROM uploaded;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.own_delete';
    DELETE FROM storage.objects WHERE id = control_id;
    GET DIAGNOSTICS cnt = ROW_COUNT;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.cross_select_blocked';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = actor.other_object;
    results := array_append(results, format('[%s] %s: rows=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 0 THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.cross_upload_blocked';
    blocked := false;
    BEGIN
      INSERT INTO storage.objects (id, bucket_id, name) VALUES
        (denied_id, 'case-evidences', actor.other_org || '/' || actor.other_case || '/denied.png');
    EXCEPTION WHEN insufficient_privilege THEN
      blocked := position('row-level security' IN lower(SQLERRM)) > 0;
    END;
    results := array_append(results, format('[%s] %s: rejected by RLS=%s (expected true)',
      CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, label, blocked));
    IF NOT blocked THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.cross_delete_blocked';
    DELETE FROM storage.objects WHERE id = actor.other_object;
    GET DIAGNOSTICS cnt = ROW_COUNT;
    results := array_append(results, format('[%s] %s: rows=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 0 THEN failures := array_append(failures, label); END IF;

    RESET ROLE;
    label := 'storage.' || actor.direction || '.other_evidence_preserved';
    SELECT count(*) INTO cnt FROM storage.objects
      WHERE id = actor.other_object AND bucket_id = 'case-evidences' AND name = target_path;
    results := array_append(results, format('[%s] %s: rows=%s (expected 1)',
      CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 1 THEN failures := array_append(failures, label); END IF;

    label := 'storage.' || actor.direction || '.denied_upload_not_stored';
    SELECT count(*) INTO cnt FROM storage.objects WHERE id = denied_id;
    results := array_append(results, format('[%s] %s: rows=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, label, cnt));
    IF cnt <> 0 THEN failures := array_append(failures, label); END IF;
  END LOOP;

  FOREACH result IN ARRAY results LOOP RAISE NOTICE '%', result; END LOOP;
  IF cardinality(results) <> 16 THEN
    RAISE EXCEPTION 'Expected 16 cross-organization Storage checks, but ran %', cardinality(results);
  END IF;
  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Cross-organization Storage tests failed: %', array_to_string(failures, '; ');
  END IF;
END $$;

ROLLBACK;