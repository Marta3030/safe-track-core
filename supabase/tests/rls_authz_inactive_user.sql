-- Automated authorization tests verifying that a deactivated user (profiles.is_active = false)
-- cannot read or modify any data belonging to their organization, nor reactivate themselves.
-- Runs inside BEGIN ... ROLLBACK so no test rows persist.
BEGIN;

DO $$
DECLARE
  org_a uuid := gen_random_uuid();
  wc_a uuid := gen_random_uuid();
  area_a uuid := gen_random_uuid();
  active_admin_a uuid := gen_random_uuid();
  inactive_admin_a uuid := gen_random_uuid();
  peer_a uuid := gen_random_uuid();
  case_a uuid := gen_random_uuid();
  case_del_a uuid := gen_random_uuid();
  inv_a uuid := gen_random_uuid();
  plan_a uuid := gen_random_uuid();
  action_a uuid := gen_random_uuid();
  hazard_a uuid := gen_random_uuid();
  training_a uuid := gen_random_uuid();
  cnt int;
  got_active boolean;
  blocked boolean;
  txt text;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  -- 1. Seed one organization with an active admin, a deactivated admin (also assigned to records),
  --    and an active peer, plus baseline organizational records.
  INSERT INTO public.organizations (id, name) VALUES
    (org_a, 'Inactive AuthZ Org A');

  INSERT INTO public.work_centers (id, organization_id, name) VALUES
    (wc_a, org_a, 'Centro Org A');

  INSERT INTO public.areas (id, work_center_id, name) VALUES
    (area_a, wc_a, 'Area Org A');

  INSERT INTO auth.users (id, email, aud, role) VALUES
    (active_admin_a,   'active-admin-'   || org_a || '@test.local', 'authenticated', 'authenticated'),
    (inactive_admin_a, 'inactive-admin-' || org_a || '@test.local', 'authenticated', 'authenticated'),
    (peer_a,           'peer-a-'         || org_a || '@test.local', 'authenticated', 'authenticated');

  INSERT INTO public.profiles (id, full_name, organization_id, is_active) VALUES
    (active_admin_a,   'Admin Activo A',    org_a, true),
    (inactive_admin_a, 'Admin Inactivo A',  org_a, false),
    (peer_a,           'Supervisor Peer A', org_a, true)
  ON CONFLICT (id) DO UPDATE
    SET full_name = EXCLUDED.full_name,
        organization_id = EXCLUDED.organization_id,
        is_active = EXCLUDED.is_active;

  INSERT INTO public.user_roles (user_id, role) VALUES
    (active_admin_a,   'administrador'),
    (inactive_admin_a, 'administrador'),
    (peer_a,           'supervisor');

  INSERT INTO public.cases (id, organization_id, work_center_id, area_id, code, title, reported_by, assigned_to, created_by) VALUES
    (case_a,     org_a, wc_a, area_a, 'INA-A-' || substr(case_a::text, 1, 8),     'Caso Org A',            inactive_admin_a, inactive_admin_a, active_admin_a),
    (case_del_a, org_a, wc_a, area_a, 'INA-D-' || substr(case_del_a::text, 1, 8), 'Caso Org A eliminable', inactive_admin_a, inactive_admin_a, active_admin_a);

  INSERT INTO public.investigations (id, case_id, lead_investigator_id, facts_summary, created_by) VALUES
    (inv_a, case_a, inactive_admin_a, 'Hechos Org A', active_admin_a);

  INSERT INTO public.action_plans (id, organization_id, case_id, title, owner_id, created_by) VALUES
    (plan_a, org_a, case_a, 'Plan Org A', inactive_admin_a, active_admin_a);

  INSERT INTO public.actions (id, action_plan_id, description, responsible_id, created_by) VALUES
    (action_a, plan_a, 'Accion Org A', inactive_admin_a, active_admin_a);

  INSERT INTO public.hazards (id, organization_id, work_center_id, area_id, activity, hazard, risk, owner_id, created_by) VALUES
    (hazard_a, org_a, wc_a, area_a, 'Operacion grua', 'Carga suspendida', 'Aplastamiento', inactive_admin_a, active_admin_a);

  INSERT INTO public.trainings (id, organization_id, work_center_id, area_id, title, responsible_id, created_by) VALUES
    (training_a, org_a, wc_a, area_a, 'Capacitacion Org A', inactive_admin_a, active_admin_a);

  INSERT INTO public.audit_log (organization_id, actor_id, entity, record_id, action, summary) VALUES
    (org_a, active_admin_a, 'cases', case_a, 'create', 'Registro de auditoria Org A');

  -- =========================================================================
  -- 2. DEACTIVATED USER CANNOT READ ORGANIZATION DATA (11 checks)
  -- =========================================================================
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', inactive_admin_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO cnt FROM public.organizations WHERE id = org_a;
  results := array_append(results, format('[%s] organizations.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'organizations.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.work_centers WHERE id = wc_a;
  results := array_append(results, format('[%s] work_centers.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'work_centers.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.profiles WHERE organization_id = org_a AND id <> inactive_admin_a;
  results := array_append(results, format('[%s] profiles.inactive_select_peers_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'profiles.inactive_select_peers_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.user_roles WHERE user_id IN (active_admin_a, peer_a);
  results := array_append(results, format('[%s] user_roles.inactive_select_peers_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'user_roles.inactive_select_peers_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.cases WHERE id = case_a;
  results := array_append(results, format('[%s] cases.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'cases.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.investigations WHERE id = inv_a;
  results := array_append(results, format('[%s] investigations.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'investigations.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.action_plans WHERE id = plan_a;
  results := array_append(results, format('[%s] action_plans.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'action_plans.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.actions WHERE id = action_a;
  results := array_append(results, format('[%s] actions.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'actions.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.hazards WHERE id = hazard_a;
  results := array_append(results, format('[%s] hazards.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'hazards.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.trainings WHERE id = training_a;
  results := array_append(results, format('[%s] trainings.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'trainings.inactive_select_blocked'); END IF;

  SELECT count(*) INTO cnt FROM public.audit_log WHERE organization_id = org_a;
  results := array_append(results, format('[%s] audit_log.inactive_select_blocked: rows=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'audit_log.inactive_select_blocked'); END IF;

  -- =========================================================================
  -- 3. DEACTIVATED USER CANNOT MODIFY ORGANIZATION DATA OR REACTIVATE SELF (13 checks)
  -- =========================================================================
  UPDATE public.organizations SET name = 'Org Hack' WHERE id = org_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] organizations.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'organizations.inactive_update_blocked'); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.work_centers (organization_id, name) VALUES (org_a, 'Centro Hack');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] work_centers.inactive_insert_blocked: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED work_centers INSERT by inactive user' END));
  IF NOT blocked THEN failures := array_append(failures, 'work_centers.inactive_insert_blocked'); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.cases (organization_id, title) VALUES (org_a, 'Caso Hack');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] cases.inactive_insert_blocked: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cases INSERT by inactive user' END));
  IF NOT blocked THEN failures := array_append(failures, 'cases.inactive_insert_blocked'); END IF;

  UPDATE public.cases SET title = 'Caso Hack' WHERE id = case_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'cases.inactive_update_blocked'); END IF;

  DELETE FROM public.cases WHERE id = case_del_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.inactive_delete_blocked: deleted=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'cases.inactive_delete_blocked'); END IF;

  UPDATE public.investigations SET facts_summary = 'Inv Hack' WHERE id = inv_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] investigations.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'investigations.inactive_update_blocked'); END IF;

  UPDATE public.action_plans SET title = 'Plan Hack' WHERE id = plan_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] action_plans.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'action_plans.inactive_update_blocked'); END IF;

  UPDATE public.actions SET description = 'Accion Hack' WHERE id = action_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] actions.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'actions.inactive_update_blocked'); END IF;

  UPDATE public.hazards SET risk = 'Riesgo Hack' WHERE id = hazard_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] hazards.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'hazards.inactive_update_blocked'); END IF;

  UPDATE public.trainings SET title = 'Cap Hack' WHERE id = training_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] trainings.inactive_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'trainings.inactive_update_blocked'); END IF;

  UPDATE public.user_roles SET role = 'administrador' WHERE user_id = peer_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] user_roles.inactive_admin_update_peer_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'user_roles.inactive_admin_update_peer_blocked'); END IF;

  UPDATE public.profiles SET is_active = false, full_name = 'Peer Hack' WHERE id = peer_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] profiles.inactive_admin_update_peer_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'profiles.inactive_admin_update_peer_blocked'); END IF;

  -- Last inactive check: cannot reactivate self via own profile UPDATE
  UPDATE public.profiles SET is_active = true WHERE id = inactive_admin_a;

  -- Verify ground truth after inactive user attempts
  RESET ROLE;

  SELECT is_active INTO got_active FROM public.profiles WHERE id = inactive_admin_a;
  results := array_append(results, format('[%s] profiles.inactive_cannot_self_reactivate: is_active=%s (expected false)',
    CASE WHEN NOT got_active THEN 'PASS' ELSE 'FAIL' END, got_active));
  IF got_active THEN
    failures := array_append(failures, 'profiles.inactive_cannot_self_reactivate');
  END IF;

  -- =========================================================================
  -- 4. POSITIVE CONTROL: ACTIVE MEMBER OF SAME ORG CAN READ & UPDATE (2 checks)
  -- =========================================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', active_admin_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  SELECT count(*) INTO cnt FROM public.cases WHERE id = case_a;
  results := array_append(results, format('[%s] cases.active_member_select_allowed: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'cases.active_member_select_allowed'); END IF;

  UPDATE public.cases SET title = 'Caso Org A actualizado' WHERE id = case_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] cases.active_member_update_allowed: updated=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'cases.active_member_update_allowed'); END IF;

  RESET ROLE;

  FOREACH txt IN ARRAY results LOOP
    RAISE NOTICE '%', txt;
  END LOOP;

  IF COALESCE(array_length(results, 1), 0) <> 26 THEN
    RAISE EXCEPTION 'Expected 26 inactive-user authz checks, but ran %', COALESCE(array_length(results, 1), 0);
  END IF;

  IF array_length(failures, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Inactive-user authorization tests failed (% failed): % | FULL REPORT: %',
      array_length(failures, 1),
      array_to_string(failures, '; '),
      array_to_string(results, ' | ');
  END IF;
END $$;

ROLLBACK;