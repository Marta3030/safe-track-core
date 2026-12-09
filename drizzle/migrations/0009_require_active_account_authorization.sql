CREATE OR REPLACE FUNCTION public.is_active_account()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND is_active = true);
$$;
REVOKE ALL ON FUNCTION public.is_active_account() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_active_account() TO authenticated, service_role;
COMMENT ON FUNCTION public.is_active_account() IS 'Checks persisted account status without recursive profiles RLS; missing profiles fail closed.';

CREATE OR REPLACE FUNCTION public.current_org_id()
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT organization_id FROM public.profiles WHERE id = auth.uid() AND is_active = true;
$$;
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_roles r JOIN public.profiles p ON p.id = r.user_id
    WHERE r.user_id = _user_id AND r.role = _role AND p.is_active = true
  );
$$;
REVOKE EXECUTE ON FUNCTION public.current_org_id(), public.has_role(uuid, public.app_role) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_org_id(), public.has_role(uuid, public.app_role) TO authenticated, service_role;

-- Restrictive policies intersect every existing permissive grant, including owner/self paths.
-- Existing organization and role policies remain unchanged.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'action_plans','action_verifications','actions','areas','audit_log','case_events',
    'case_evidences','cases','causal_analysis_history','departments','hazard_reviews',
    'hazards','investigation_causes','investigation_interviews','investigation_why_analyses',
    'investigations','notifications','organizations','profiles','risk_matrices',
    'training_attendees','trainings','user_roles','work_centers'
  ] LOOP
    EXECUTE format('CREATE POLICY require_active_account ON public.%I AS RESTRICTIVE FOR ALL TO authenticated USING ((SELECT public.is_active_account())) WITH CHECK ((SELECT public.is_active_account()))', t);
  END LOOP;
END $$;

-- Storage is already scoped through current_org_id(); add a conjunctive active-account gate.
CREATE POLICY case_evidences_require_active_account ON storage.objects
AS RESTRICTIVE FOR ALL TO authenticated
USING (bucket_id IS DISTINCT FROM 'case-evidences' OR (SELECT public.is_active_account()))
WITH CHECK (bucket_id IS DISTINCT FROM 'case-evidences' OR (SELECT public.is_active_account()));