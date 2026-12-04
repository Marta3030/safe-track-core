-- Automated cross-organization RLS tests for the 5 tables covered by the 12 findings:
-- cases, investigations, investigation_causes, investigation_interviews, action_plans.
-- Runs inside a single rolled-back transaction: no rows persist in any table.
BEGIN;

DO $$
DECLARE
  org_a uuid := gen_random_uuid();
  org_b uuid := gen_random_uuid();
  user_a uuid := gen_random_uuid();
  user_b uuid := gen_random_uuid();
  case_a uuid := gen_random_uuid();
  case_b uuid := gen_random_uuid();
  inv_a uuid := gen_random_uuid();
  cause_a uuid := gen_random_uuid();
  interview_a uuid := gen_random_uuid();
  plan_a uuid := gen_random_uuid();
  plan_b uuid := gen_random_uuid();
  tmp_id uuid;
  cnt int;
  txt text;
  blocked boolean;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  -- 1. Seed two isolated organizations and two prevencionista users (rolled back at end)
  INSERT INTO public.organizations (id, name) VALUES
    (org_a, 'RLS Test Org A'),
    (org_b, 'RLS Test Org B');

  INSERT INTO auth.users (id, email, aud, role) VALUES
    (user_a, 'rls-a-' || org_a || '@test.local', 'authenticated', 'authenticated'),
    (user_b, 'rls-b-' || org_b || '@test.local', 'authenticated', 'authenticated');

  INSERT INTO public.profiles (id, full_name, organization_id, is_active) VALUES
    (user_a, 'Prevencionista A', org_a, true),
    (user_b, 'Prevencionista B', org_b, true)
  ON CONFLICT (id) DO UPDATE
    SET organization_id = EXCLUDED.organization_id, is_active = true;

  INSERT INTO public.user_roles (user_id, role) VALUES
    (user_a, 'prevencionista'),
    (user_b, 'prevencionista');

  -- 2. Seed baseline records for Org A (and own records for Org B to test org reassignment)
  INSERT INTO public.cases (id, organization_id, code, title, reported_by, created_by) VALUES
    (case_a, org_a, 'RLS-A-' || substr(case_a::text, 1, 8), 'Caso A original', user_a, user_a),
    (case_b, org_b, 'RLS-B-' || substr(case_b::text, 1, 8), 'Caso B original', user_b, user_b);

  INSERT INTO public.investigations (id, case_id, lead_investigator_id, facts_summary, created_by) VALUES
    (inv_a, case_a, user_a, 'Hechos A', user_a);

  INSERT INTO public.investigation_causes (id, investigation_id, description, created_by) VALUES
    (cause_a, inv_a, 'Causa A original', user_a);

  INSERT INTO public.investigation_interviews (id, investigation_id, interviewee_name, notes, created_by) VALUES
    (interview_a, inv_a, 'Testigo A', 'Nota A', user_a);

  INSERT INTO public.action_plans (id, organization_id, case_id, title, owner_id, created_by) VALUES
    (plan_a, org_a, case_a, 'Plan A original', user_a, user_a),
    (plan_b, org_b, case_b, 'Plan B original', user_b, user_b);

  -- =========================================================================
  -- 3. CROSS-ORG NEGATIVE TESTS AS USER B (Org B)
  -- =========================================================================
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', user_b::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  -- --- cases ---
  SELECT count(*) INTO cnt FROM public.cases WHERE id = case_a;
  results := array_append(results, format('[%s] cases.cross_org_select: visible rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('cases.cross_org_select (visible=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.cases (organization_id, code, title, reported_by, created_by)
      VALUES (org_a, 'RLS-X-' || substr(org_a::text, 1, 8), 'Caso intruso B->A', user_b, user_b);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] cases.cross_org_insert: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org INSERT into Org A' END));
  IF NOT blocked THEN failures := array_append(failures, 'cases.cross_org_insert (ALLOWED cross-org INSERT into Org A)'); END IF;

  UPDATE public.cases SET title = 'Hackeado B' WHERE id = case_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.cross_org_update_target: updated rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('cases.cross_org_update_target (updated=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    UPDATE public.cases SET organization_id = org_a WHERE id = case_b;
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] cases.cross_org_update_reassign_org: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED reassigning own case to Org A' END));
  IF NOT blocked THEN failures := array_append(failures, 'cases.cross_org_update_reassign_org (ALLOWED reassigning own case to Org A)'); END IF;

  DELETE FROM public.cases WHERE id = case_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.cross_org_delete: deleted rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('cases.cross_org_delete (deleted=%s)', cnt)); END IF;

  -- --- investigations ---
  SELECT count(*) INTO cnt FROM public.investigations WHERE id = inv_a;
  results := array_append(results, format('[%s] investigations.cross_org_select: visible rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigations.cross_org_select (visible=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.investigations (case_id, lead_investigator_id, created_by)
      VALUES (case_a, user_b, user_b);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] investigations.cross_org_insert: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org INSERT' END));
  IF NOT blocked THEN failures := array_append(failures, 'investigations.cross_org_insert (ALLOWED cross-org INSERT)'); END IF;

  UPDATE public.investigations SET facts_summary = 'Hackeado B' WHERE id = inv_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigations.cross_org_update: updated rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigations.cross_org_update (updated=%s)', cnt)); END IF;

  DELETE FROM public.investigations WHERE id = inv_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigations.cross_org_delete: deleted rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigations.cross_org_delete (deleted=%s)', cnt)); END IF;

  -- --- investigation_causes ---
  SELECT count(*) INTO cnt FROM public.investigation_causes WHERE id = cause_a;
  results := array_append(results, format('[%s] investigation_causes.cross_org_select: visible rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_causes.cross_org_select (visible=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.investigation_causes (investigation_id, description, created_by)
      VALUES (inv_a, 'Causa intrusa B->A', user_b);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] investigation_causes.cross_org_insert: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org INSERT' END));
  IF NOT blocked THEN failures := array_append(failures, 'investigation_causes.cross_org_insert (ALLOWED cross-org INSERT)'); END IF;

  UPDATE public.investigation_causes SET description = 'Hackeado B' WHERE id = cause_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_causes.cross_org_update: updated rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_causes.cross_org_update (updated=%s)', cnt)); END IF;

  DELETE FROM public.investigation_causes WHERE id = cause_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_causes.cross_org_delete: deleted rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_causes.cross_org_delete (deleted=%s)', cnt)); END IF;

  -- --- investigation_interviews ---
  SELECT count(*) INTO cnt FROM public.investigation_interviews WHERE id = interview_a;
  results := array_append(results, format('[%s] investigation_interviews.cross_org_select: visible rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_interviews.cross_org_select (visible=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.investigation_interviews (investigation_id, interviewee_name, created_by)
      VALUES (inv_a, 'Intruso B', user_b);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] investigation_interviews.cross_org_insert: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org INSERT' END));
  IF NOT blocked THEN failures := array_append(failures, 'investigation_interviews.cross_org_insert (ALLOWED cross-org INSERT)'); END IF;

  UPDATE public.investigation_interviews SET notes = 'Hackeado B' WHERE id = interview_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_interviews.cross_org_update: updated rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_interviews.cross_org_update (updated=%s)', cnt)); END IF;

  DELETE FROM public.investigation_interviews WHERE id = interview_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_interviews.cross_org_delete: deleted rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('investigation_interviews.cross_org_delete (deleted=%s)', cnt)); END IF;

  -- --- action_plans ---
  SELECT count(*) INTO cnt FROM public.action_plans WHERE id = plan_a;
  results := array_append(results, format('[%s] action_plans.cross_org_select: visible rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('action_plans.cross_org_select (visible=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.action_plans (organization_id, case_id, title, owner_id, created_by)
      VALUES (org_a, case_a, 'Plan intruso B->A', user_b, user_b);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] action_plans.cross_org_insert: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org INSERT' END));
  IF NOT blocked THEN failures := array_append(failures, 'action_plans.cross_org_insert (ALLOWED cross-org INSERT)'); END IF;

  UPDATE public.action_plans SET title = 'Hackeado B' WHERE id = plan_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] action_plans.cross_org_update_target: updated rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('action_plans.cross_org_update_target (updated=%s)', cnt)); END IF;

  blocked := false;
  BEGIN
    UPDATE public.action_plans SET organization_id = org_a WHERE id = plan_b;
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] action_plans.cross_org_update_reassign_org: %s', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END, CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED reassigning own plan to Org A' END));
  IF NOT blocked THEN failures := array_append(failures, 'action_plans.cross_org_update_reassign_org (ALLOWED reassigning own plan to Org A)'); END IF;

  DELETE FROM public.action_plans WHERE id = plan_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] action_plans.cross_org_delete: deleted rows=%s (expected 0)', CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, format('action_plans.cross_org_delete (deleted=%s)', cnt)); END IF;

  -- =========================================================================
  -- 4. POSITIVE CONTROLS AS USER A (Org A) + INTEGRITY CHECK
  -- =========================================================================
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', user_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  SELECT title INTO txt FROM public.cases WHERE id = case_a;
  UPDATE public.cases SET title = 'Caso A editado' WHERE id = case_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.same_org_select_update: title=%s, updated=%s', CASE WHEN txt = 'Caso A original' AND cnt = 1 THEN 'PASS' ELSE 'FAIL' END, coalesce(txt, '<null>'), cnt));
  IF txt IS DISTINCT FROM 'Caso A original' OR cnt <> 1 THEN failures := array_append(failures, 'cases.same_org_select_update'); END IF;

  SELECT facts_summary INTO txt FROM public.investigations WHERE id = inv_a;
  UPDATE public.investigations SET facts_summary = 'Hechos A editado' WHERE id = inv_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigations.same_org_select_update: facts=%s, updated=%s', CASE WHEN txt = 'Hechos A' AND cnt = 1 THEN 'PASS' ELSE 'FAIL' END, coalesce(txt, '<null>'), cnt));
  IF txt IS DISTINCT FROM 'Hechos A' OR cnt <> 1 THEN failures := array_append(failures, 'investigations.same_org_select_update'); END IF;

  SELECT description INTO txt FROM public.investigation_causes WHERE id = cause_a;
  UPDATE public.investigation_causes SET description = 'Causa A editada' WHERE id = cause_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_causes.same_org_select_update: desc=%s, updated=%s', CASE WHEN txt = 'Causa A original' AND cnt = 1 THEN 'PASS' ELSE 'FAIL' END, coalesce(txt, '<null>'), cnt));
  IF txt IS DISTINCT FROM 'Causa A original' OR cnt <> 1 THEN failures := array_append(failures, 'investigation_causes.same_org_select_update'); END IF;

  SELECT notes INTO txt FROM public.investigation_interviews WHERE id = interview_a;
  UPDATE public.investigation_interviews SET notes = 'Nota A editada' WHERE id = interview_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigation_interviews.same_org_select_update: notes=%s, updated=%s', CASE WHEN txt = 'Nota A' AND cnt = 1 THEN 'PASS' ELSE 'FAIL' END, coalesce(txt, '<null>'), cnt));
  IF txt IS DISTINCT FROM 'Nota A' OR cnt <> 1 THEN failures := array_append(failures, 'investigation_interviews.same_org_select_update'); END IF;

  SELECT title INTO txt FROM public.action_plans WHERE id = plan_a;
  UPDATE public.action_plans SET title = 'Plan A editado' WHERE id = plan_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] action_plans.same_org_select_update: title=%s, updated=%s', CASE WHEN txt = 'Plan A original' AND cnt = 1 THEN 'PASS' ELSE 'FAIL' END, coalesce(txt, '<null>'), cnt));
  IF txt IS DISTINCT FROM 'Plan A original' OR cnt <> 1 THEN failures := array_append(failures, 'action_plans.same_org_select_update'); END IF;

  -- Positive INSERT + DELETE roundtrip on own org (confirms writes work for Org A)
  INSERT INTO public.action_plans (organization_id, case_id, title, owner_id, created_by)
    VALUES (org_a, case_a, 'Plan temporal A', user_a, user_a) RETURNING id INTO tmp_id;
  DELETE FROM public.action_plans WHERE id = tmp_id;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] action_plans.same_org_insert_delete: deleted=%s', CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, format('action_plans.same_org_insert_delete (deleted=%s)', cnt)); END IF;

  RESET ROLE;

  -- Report all results
  FOREACH txt IN ARRAY results LOOP
    RAISE NOTICE '%', txt;
  END LOOP;

  IF COALESCE(array_length(results, 1), 0) <> 28 THEN
    RAISE EXCEPTION 'Expected 28 RLS checks, but ran %', COALESCE(array_length(results, 1), 0);
  END IF;

  IF array_length(failures, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'RLS cross-org tests failed (% failed): % | FULL REPORT: %',
      array_length(failures, 1),
      array_to_string(failures, '; '),
      array_to_string(results, ' | ');
  END IF;
END $$;

ROLLBACK;