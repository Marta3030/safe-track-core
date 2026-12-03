-- Scope SELECT (and overlapping FOR ALL) policies to the caller's organization

-- 1. public.cases
DROP POLICY IF EXISTS "cases_select_auth" ON public.cases;
DROP POLICY IF EXISTS "cases_select" ON public.cases;
CREATE POLICY "cases_select"
  ON public.cases
  FOR SELECT
  TO authenticated
  USING (organization_id = (SELECT public.current_org_id()));

-- 2. public.investigations
DROP POLICY IF EXISTS "investigations_select" ON public.investigations;
CREATE POLICY "investigations_select"
  ON public.investigations
  FOR SELECT
  TO authenticated
  USING (public.case_in_my_org(case_id));

DROP POLICY IF EXISTS "investigations_write" ON public.investigations;
DROP POLICY IF EXISTS "investigations_insert" ON public.investigations;
DROP POLICY IF EXISTS "investigations_update" ON public.investigations;
DROP POLICY IF EXISTS "investigations_delete" ON public.investigations;

CREATE POLICY "investigations_insert"
  ON public.investigations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    public.case_in_my_org(case_id)
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR lead_investigator_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "investigations_update"
  ON public.investigations
  FOR UPDATE
  TO authenticated
  USING (
    public.case_in_my_org(case_id)
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR lead_investigator_id = (SELECT auth.uid())
    )
  )
  WITH CHECK (
    public.case_in_my_org(case_id)
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR lead_investigator_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "investigations_delete"
  ON public.investigations
  FOR DELETE
  TO authenticated
  USING (
    public.case_in_my_org(case_id)
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR lead_investigator_id = (SELECT auth.uid())
    )
  );

-- 3. public.investigation_causes
DROP POLICY IF EXISTS "causes_select" ON public.investigation_causes;
CREATE POLICY "causes_select"
  ON public.investigation_causes
  FOR SELECT
  TO authenticated
  USING (public.investigation_in_my_org(investigation_id));

-- 4. public.investigation_interviews
DROP POLICY IF EXISTS "interviews_select" ON public.investigation_interviews;
CREATE POLICY "interviews_select"
  ON public.investigation_interviews
  FOR SELECT
  TO authenticated
  USING (public.investigation_in_my_org(investigation_id));

DROP POLICY IF EXISTS "interviews_write" ON public.investigation_interviews;
DROP POLICY IF EXISTS "interviews_insert" ON public.investigation_interviews;
DROP POLICY IF EXISTS "interviews_update" ON public.investigation_interviews;
DROP POLICY IF EXISTS "interviews_delete" ON public.investigation_interviews;

CREATE POLICY "interviews_insert"
  ON public.investigation_interviews
  FOR INSERT
  TO authenticated
  WITH CHECK (public.can_edit_investigation(investigation_id));

CREATE POLICY "interviews_update"
  ON public.investigation_interviews
  FOR UPDATE
  TO authenticated
  USING (public.can_edit_investigation(investigation_id))
  WITH CHECK (public.can_edit_investigation(investigation_id));

CREATE POLICY "interviews_delete"
  ON public.investigation_interviews
  FOR DELETE
  TO authenticated
  USING (public.can_edit_investigation(investigation_id));

-- 5. public.action_plans (ensure write policies are also org-scoped and do not widen SELECT)
DROP POLICY IF EXISTS "action_plans_write" ON public.action_plans;
DROP POLICY IF EXISTS "action_plans_insert" ON public.action_plans;
DROP POLICY IF EXISTS "action_plans_update" ON public.action_plans;
DROP POLICY IF EXISTS "action_plans_delete" ON public.action_plans;

CREATE POLICY "action_plans_insert"
  ON public.action_plans
  FOR INSERT
  TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.current_org_id())
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR owner_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "action_plans_update"
  ON public.action_plans
  FOR UPDATE
  TO authenticated
  USING (
    organization_id = (SELECT public.current_org_id())
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR owner_id = (SELECT auth.uid())
    )
  )
  WITH CHECK (
    organization_id = (SELECT public.current_org_id())
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR owner_id = (SELECT auth.uid())
    )
  );

CREATE POLICY "action_plans_delete"
  ON public.action_plans
  FOR DELETE
  TO authenticated
  USING (
    organization_id = (SELECT public.current_org_id())
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR owner_id = (SELECT auth.uid())
    )
  );