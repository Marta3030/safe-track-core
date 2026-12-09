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
  evidence_a uuid := gen_random_uuid();
  notification_a uuid := gen_random_uuid();
  storage_a uuid := gen_random_uuid();
  hazard_a uuid := gen_random_uuid();
  training_a uuid := gen_random_uuid();
  cnt int;
  got_active boolean;
  blocked boolean;
  txt text;
  check_row record;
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

  INSERT INTO public.actions (id, action_plan_id, description, responsible_id, created_by, status) VALUES
    (action_a, plan_a, 'Accion Org A', inactive_admin_a, active_admin_a, 'en_verificacion');

  INSERT INTO public.case_evidences (id, case_id, file_path, file_name, created_by) VALUES
    (evidence_a, case_a, org_a || '/' || case_a || '/inactive.png', 'inactive.png', inactive_admin_a);
  INSERT INTO public.notifications (id, user_id, organization_id, kind, title) VALUES
    (notification_a, inactive_admin_a, org_a, 'test', 'Aviso para usuario desactivado');
  INSERT INTO storage.objects (id, bucket_id, name) VALUES
    (storage_a, 'case-evidences', org_a || '/' || case_a || '/inactive.png');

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

  -- Additional owner/self paths and security-definer helpers (18 checks).
  -- Every query targets seeded records, so removing the active gate makes these fail.
  FOR check_row IN SELECT * FROM (VALUES
    ('account.inactive_check_false', 'SELECT public.is_active_account()::int'),
    ('account.inactive_org_null', 'SELECT (public.current_org_id() IS NOT NULL)::int'),
    ('account.inactive_role_false', format('SELECT public.has_role(%L::uuid, ''administrador'')::int', inactive_admin_a)),
    ('account.inactive_manager_false', format('SELECT public.is_hse_manager(%L::uuid)::int', inactive_admin_a)),
    ('profiles.inactive_self_read_blocked', format('SELECT count(*) FROM public.profiles WHERE id = %L::uuid', inactive_admin_a)),
    ('roles.inactive_self_read_blocked', format('SELECT count(*) FROM public.user_roles WHERE user_id = %L::uuid', inactive_admin_a)),
    ('actions.inactive_owner_update_blocked', format('WITH changed AS (UPDATE public.actions SET description = ''Hack'' WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', action_a)),
    ('actions.inactive_owner_delete_blocked', format('WITH changed AS (DELETE FROM public.actions WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', action_a)),
    ('evidences.inactive_creator_read_blocked', format('SELECT count(*) FROM public.case_evidences WHERE id = %L::uuid', evidence_a)),
    ('evidences.inactive_creator_update_blocked', format('WITH changed AS (UPDATE public.case_evidences SET description = ''Hack'' WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', evidence_a)),
    ('evidences.inactive_creator_delete_blocked', format('WITH changed AS (DELETE FROM public.case_evidences WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', evidence_a)),
    ('notifications.inactive_self_read_blocked', format('SELECT count(*) FROM public.notifications WHERE id = %L::uuid', notification_a)),
    ('notifications.inactive_self_update_blocked', format('WITH changed AS (UPDATE public.notifications SET read_at = now() WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', notification_a)),
    ('notifications.inactive_self_delete_blocked', format('WITH changed AS (DELETE FROM public.notifications WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', notification_a)),
    ('storage.inactive_read_blocked', format('SELECT count(*) FROM storage.objects WHERE id = %L::uuid', storage_a)),
    ('storage.inactive_update_blocked', format('WITH changed AS (UPDATE storage.objects SET name = %L WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', org_a || '/' || case_a || '/hack.png', storage_a)),
    ('storage.inactive_delete_blocked', format('WITH changed AS (DELETE FROM storage.objects WHERE id = %L::uuid RETURNING id) SELECT count(*) FROM changed', storage_a)),
    ('investigations.inactive_lead_edit_false', format('SELECT public.can_edit_investigation(%L::uuid)::int', inv_a))
  ) AS checks(label, query)
  LOOP
    EXECUTE check_row.query INTO cnt;
    results := array_append(results, format('[%s] %s: result=%s (expected 0)',
      CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, check_row.label, cnt));
    IF cnt IS DISTINCT FROM 0 THEN failures := array_append(failures, check_row.label); END IF;
  END LOOP;

  -- Denied INSERTs must be rejected by RLS (42501), not by missing table grants.
  blocked := false;
  BEGIN
    INSERT INTO storage.objects (bucket_id, name) VALUES
      ('case-evidences', org_a || '/' || case_a || '/new.png');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] storage.inactive_insert_blocked', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END));
  IF NOT blocked THEN failures := array_append(failures, 'storage.inactive_insert_blocked'); END IF;

  blocked := false;
  BEGIN
    INSERT INTO public.case_evidences (case_id, file_path, created_by) VALUES
      (case_a, org_a || '/' || case_a || '/new.png', inactive_admin_a);
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] evidences.inactive_insert_blocked', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END));
  IF NOT blocked THEN failures := array_append(failures, 'evidences.inactive_insert_blocked'); END IF;

  blocked := false;
  BEGIN
    PERFORM public.case_closure_checklist(case_a);
  EXCEPTION WHEN raise_exception THEN
    blocked := SQLERRM = 'Sin acceso';
  END;
  results := array_append(results, format('[%s] cases.inactive_checklist_blocked', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END));
  IF NOT blocked THEN failures := array_append(failures, 'cases.inactive_checklist_blocked'); END IF;

  blocked := false;
  BEGIN
    PERFORM public.verify_action(action_a, true, true, true, true, 'eficaz', NULL, current_date);
  EXCEPTION WHEN raise_exception THEN
    blocked := SQLERRM = 'Sólo prevención o administración puede verificar eficacia';
  END;
  results := array_append(results, format('[%s] actions.inactive_verification_blocked', CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END));
  IF NOT blocked THEN failures := array_append(failures, 'actions.inactive_verification_blocked'); END IF;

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

  SELECT count(*) INTO cnt FROM storage.objects WHERE id = storage_a;
  results := array_append(results, format('[%s] storage.active_member_read_allowed: rows=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'storage.active_member_read_allowed'); END IF;

  SELECT (public.is_active_account() AND public.current_org_id() = org_a
    AND public.has_role(active_admin_a, 'administrador'))::int INTO cnt;
  results := array_append(results, format('[%s] account.active_admin_permissions_preserved: result=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt IS DISTINCT FROM 1 THEN failures := array_append(failures, 'account.active_admin_permissions_preserved'); END IF;

  RESET ROLE;

  FOREACH txt IN ARRAY results LOOP
    RAISE NOTICE '%', txt;
  END LOOP;

  IF COALESCE(array_length(results, 1), 0) <> 50 THEN
    RAISE EXCEPTION 'Expected 50 inactive-user authz checks, but ran %', COALESCE(array_length(results, 1), 0);
  END IF;

  IF array_length(failures, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Inactive-user authorization tests failed (% failed): % | FULL REPORT: %',
      array_length(failures, 1),
      array_to_string(failures, '; '),
      array_to_string(results, ' | ');
  END IF;
END $$;

ROLLBACK;