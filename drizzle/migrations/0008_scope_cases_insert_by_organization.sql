DROP POLICY IF EXISTS "cases_insert" ON public.cases;
CREATE POLICY "cases_insert"
  ON public.cases
  FOR INSERT
  TO authenticated
  WITH CHECK (
    organization_id = (SELECT public.current_org_id())
    AND (
      (SELECT public.is_hse_manager((SELECT auth.uid())))
      OR (SELECT public.has_role((SELECT auth.uid()), 'supervisor'::public.app_role))
    )
  );