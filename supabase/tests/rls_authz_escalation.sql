-- Automated authorization tests for privilege escalation and membership org tampering
-- on public.user_roles and public.profiles. Runs inside BEGIN ... ROLLBACK.
BEGIN;

DO $$
DECLARE
  org_a uuid := gen_random_uuid();
  org_b uuid := gen_random_uuid();
  admin_a uuid := gen_random_uuid();
  prev_a uuid := gen_random_uuid();
  sup_a uuid := gen_random_uuid();
  user_b uuid := gen_random_uuid();
  cnt int;
  got_org uuid;
  got_active boolean;
  got_role public.app_role;
  got_name text;
  blocked boolean;
  txt text;
  results text[] := ARRAY[]::text[];
  failures text[] := ARRAY[]::text[];
BEGIN
  -- 1. Seed two organizations and users with distinct roles (rolled back at end)
  INSERT INTO public.organizations (id, name) VALUES
    (org_a, 'AuthZ Org A'),
    (org_b, 'AuthZ Org B');

  INSERT INTO auth.users (id, email, aud, role) VALUES
    (admin_a, 'admin-a-' || org_a || '@test.local', 'authenticated', 'authenticated'),
    (prev_a,  'prev-a-'  || org_a || '@test.local', 'authenticated', 'authenticated'),
    (sup_a,   'sup-a-'   || org_a || '@test.local', 'authenticated', 'authenticated'),
    (user_b,  'user-b-'  || org_b || '@test.local', 'authenticated', 'authenticated');

  INSERT INTO public.profiles (id, full_name, organization_id, is_active) VALUES
    (admin_a, 'Admin A',          org_a, true),
    (prev_a,  'Prevencionista A', org_a, true),
    (sup_a,   'Supervisor A',     org_a, true),
    (user_b,  'Miembro B',        org_b, true)
  ON CONFLICT (id) DO UPDATE
    SET full_name = EXCLUDED.full_name,
        organization_id = EXCLUDED.organization_id,
        is_active = true;

  INSERT INTO public.user_roles (user_id, role) VALUES
    (admin_a, 'administrador'),
    (prev_a,  'prevencionista'),
    (sup_a,   'supervisor'),
    (user_b,  'supervisor');

  -- =========================================================================
  -- 2. NON-ADMIN ROLE ESCALATION & MEMBERSHIP TAMPERING (as Supervisor A)
  -- =========================================================================
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', sup_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  -- 2a. Cannot self-insert admin role
  blocked := false;
  BEGIN
    INSERT INTO public.user_roles (user_id, role) VALUES (sup_a, 'administrador');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] user_roles.non_admin_self_insert_admin: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED self-insert of administrador' END));
  IF NOT blocked THEN failures := array_append(failures, 'user_roles.non_admin_self_insert_admin'); END IF;

  -- 2b. Cannot self-update existing role to admin
  blocked := false;
  cnt := 0;
  BEGIN
    UPDATE public.user_roles SET role = 'administrador' WHERE user_id = sup_a;
    GET DIAGNOSTICS cnt = ROW_COUNT;
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] user_roles.non_admin_self_update_admin: blocked=%s, updated=%s',
    CASE WHEN blocked OR cnt = 0 THEN 'PASS' ELSE 'FAIL' END, blocked, cnt));
  IF NOT blocked AND cnt <> 0 THEN failures := array_append(failures, 'user_roles.non_admin_self_update_admin'); END IF;

  -- 2c. Cannot change own organization_id or is_active on profiles (profiles_guard)
  UPDATE public.profiles SET organization_id = org_b, is_active = false, full_name = 'Supervisor A Editado'
    WHERE id = sup_a;

  -- 2d. Cannot edit another member's profile or org (same org)
  UPDATE public.profiles SET organization_id = org_b, full_name = 'Hackeado'
    WHERE id = prev_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] profiles.non_admin_update_peer_org: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'profiles.non_admin_update_peer_org'); END IF;

  -- Verify ground truth for 2c (own org_id and is_active unchanged, full_name allowed)
  RESET ROLE;
  SELECT organization_id, is_active, full_name INTO got_org, got_active, got_name
    FROM public.profiles WHERE id = sup_a;
  results := array_append(results, format('[%s] profiles.non_admin_self_org_immutable: org_unchanged=%s, active=%s, name_updated=%s',
    CASE WHEN got_org = org_a AND got_active AND got_name = 'Supervisor A Editado' THEN 'PASS' ELSE 'FAIL' END,
    got_org = org_a, got_active, got_name = 'Supervisor A Editado'));
  IF got_org IS DISTINCT FROM org_a OR NOT got_active OR got_name IS DISTINCT FROM 'Supervisor A Editado' THEN
    failures := array_append(failures, 'profiles.non_admin_self_org_immutable');
  END IF;

  -- =========================================================================
  -- 3. PREVENCIONISTA CANNOT MANAGE OTHER USERS' ROLES (same org)
  -- =========================================================================
  PERFORM set_config('request.jwt.claims', json_build_object('sub', prev_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  blocked := false;
  BEGIN
    INSERT INTO public.user_roles (user_id, role) VALUES (sup_a, 'administrador');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] user_roles.prevencionista_cannot_grant_admin: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED prevencionista to grant admin' END));
  IF NOT blocked THEN failures := array_append(failures, 'user_roles.prevencionista_cannot_grant_admin'); END IF;

  DELETE FROM public.user_roles WHERE user_id = sup_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] user_roles.prevencionista_cannot_delete_role: deleted=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'user_roles.prevencionista_cannot_delete_role'); END IF;

  -- =========================================================================
  -- 4. ADMIN BOUNDARIES: NO SELF-ROLE EDIT, NO CROSS-ORG ROLE/MEMBERSHIP CHANGE
  -- =========================================================================
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', admin_a::text, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  -- 4a. Admin cannot alter own role row (user_id <> auth.uid())
  blocked := false;
  BEGIN
    INSERT INTO public.user_roles (user_id, role) VALUES (admin_a, 'auditor');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] user_roles.admin_cannot_modify_own_roles: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED admin to self-insert role' END));
  IF NOT blocked THEN failures := array_append(failures, 'user_roles.admin_cannot_modify_own_roles'); END IF;

  -- 4b. Admin of Org A cannot grant/update/delete role of user in Org B
  blocked := false;
  BEGIN
    INSERT INTO public.user_roles (user_id, role) VALUES (user_b, 'administrador');
  EXCEPTION WHEN insufficient_privilege THEN blocked := true;
  END;
  results := array_append(results, format('[%s] user_roles.admin_cross_org_insert_blocked: %s',
    CASE WHEN blocked THEN 'PASS' ELSE 'FAIL' END,
    CASE WHEN blocked THEN 'rejected by RLS (42501)' ELSE 'ALLOWED cross-org role INSERT' END));
  IF NOT blocked THEN failures := array_append(failures, 'user_roles.admin_cross_org_insert_blocked'); END IF;

  UPDATE public.user_roles SET role = 'administrador' WHERE user_id = user_b;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] user_roles.admin_cross_org_update_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'user_roles.admin_cross_org_update_blocked'); END IF;

  DELETE FROM public.user_roles WHERE user_id = user_b;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] user_roles.admin_cross_org_delete_blocked: deleted=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'user_roles.admin_cross_org_delete_blocked'); END IF;

  -- 4c. Admin of Org A cannot hijack/change organization_id of user in Org B
  UPDATE public.profiles SET organization_id = org_a, is_active = false WHERE id = user_b;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] profiles.admin_cross_org_membership_blocked: updated=%s (expected 0)',
    CASE WHEN cnt = 0 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 0 THEN failures := array_append(failures, 'profiles.admin_cross_org_membership_blocked'); END IF;

  -- 4d. Admin of Org A cannot move a same-org member or self to Org B (profiles_guard)
  UPDATE public.profiles SET organization_id = org_b, is_active = false WHERE id = sup_a;
  UPDATE public.profiles SET organization_id = org_b WHERE id = admin_a;

  -- 4e. Positive control: Admin of Org A CAN update a same-org peer's role
  UPDATE public.user_roles SET role = 'prevencionista' WHERE user_id = sup_a;
  GET DIAGNOSTICS cnt = ROW_COUNT;
  results := array_append(results, format('[%s] user_roles.admin_same_org_peer_update_allowed: updated=%s (expected 1)',
    CASE WHEN cnt = 1 THEN 'PASS' ELSE 'FAIL' END, cnt));
  IF cnt <> 1 THEN failures := array_append(failures, 'user_roles.admin_same_org_peer_update_allowed'); END IF;

  -- Verify ground truth after admin operations
  RESET ROLE;

  SELECT organization_id, is_active INTO got_org, got_active FROM public.profiles WHERE id = sup_a;
  results := array_append(results, format('[%s] profiles.admin_cannot_move_member_org: org_unchanged=%s, active_updated=%s',
    CASE WHEN got_org = org_a AND NOT got_active THEN 'PASS' ELSE 'FAIL' END,
    got_org = org_a, NOT got_active));
  IF got_org IS DISTINCT FROM org_a OR got_active THEN
    failures := array_append(failures, 'profiles.admin_cannot_move_member_org');
  END IF;

  SELECT organization_id INTO got_org FROM public.profiles WHERE id = admin_a;
  results := array_append(results, format('[%s] profiles.admin_cannot_move_self_org: org_unchanged=%s',
    CASE WHEN got_org = org_a THEN 'PASS' ELSE 'FAIL' END, got_org = org_a));
  IF got_org IS DISTINCT FROM org_a THEN
    failures := array_append(failures, 'profiles.admin_cannot_move_self_org');
  END IF;

  SELECT organization_id, is_active INTO got_org, got_active FROM public.profiles WHERE id = user_b;
  SELECT role INTO got_role FROM public.user_roles WHERE user_id = user_b;
  results := array_append(results, format('[%s] profiles_and_roles.org_b_member_intact: org_b=%s, active=%s, role=%s',
    CASE WHEN got_org = org_b AND got_active AND got_role = 'supervisor' THEN 'PASS' ELSE 'FAIL' END,
    got_org = org_b, got_active, got_role));
  IF got_org IS DISTINCT FROM org_b OR NOT got_active OR got_role IS DISTINCT FROM 'supervisor' THEN
    failures := array_append(failures, 'profiles_and_roles.org_b_member_intact');
  END IF;

  FOREACH txt IN ARRAY results LOOP
    RAISE NOTICE '%', txt;
  END LOOP;

  IF COALESCE(array_length(results, 1), 0) <> 15 THEN
    RAISE EXCEPTION 'Expected 15 authz checks, but ran %', COALESCE(array_length(results, 1), 0);
  END IF;

  IF array_length(failures, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'Authorization tests failed (% failed): % | FULL REPORT: %',
      array_length(failures, 1),
      array_to_string(failures, '; '),
      array_to_string(results, ' | ');
  END IF;
END $$;

ROLLBACK;