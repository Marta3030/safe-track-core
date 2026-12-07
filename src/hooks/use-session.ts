import { useEffect, useState } from "react";
import type { Session, User } from "@supabase/supabase-js";
import { supabase } from "@/integrations/supabase/client";
import { isAppRole, type AppRole } from "@/lib/roles";

export type Profile = {
  id: string;
  full_name: string | null;
  job_title: string | null;
  organization_id: string | null;
};

export type SessionState = {
  loading: boolean;
  session: Session | null;
  user: User | null;
  profile: Profile | null;
  role: AppRole | null;
};

/**
 * Sesión activa + perfil + rol efectivo.
 * Los permisos reales se aplican en el backend mediante RLS; el rol aquí
 * sólo condiciona la interfaz. Sin un rol guardado, el valor permanece nulo.
 */
export function useSession(): SessionState {
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [role, setRole] = useState<AppRole | null>(null);
  const [loading, setLoading] = useState(true);
  const [accessLoading, setAccessLoading] = useState(false);

  useEffect(() => {
    let active = true;

    const { data: subscription } = supabase.auth.onAuthStateChange((_event, next) => {
      if (!active) return;
      setSession(next);
    });

    supabase.auth.getSession().then(({ data }) => {
      if (!active) return;
      setSession(data.session);
      setLoading(false);
    });

    return () => {
      active = false;
      subscription.subscription.unsubscribe();
    };
  }, []);

  useEffect(() => {
    const userId = session?.user.id;
    if (!userId) {
      setProfile(null);
      setRole(null);
      setAccessLoading(false);
      return;
    }

    let active = true;
    setAccessLoading(true);

    void (async () => {
      const [profileResult, roleResult] = await Promise.all([
        supabase
          .from("profiles")
          .select("id, full_name, job_title, organization_id")
          .eq("id", userId)
          .maybeSingle(),
        supabase.from("user_roles").select("role").eq("user_id", userId),
      ]);

      if (!active) return;
      setProfile((profileResult.data as Profile | null) ?? null);

      const roles = (roleResult.data ?? [])
        .map((row) => row.role)
        .filter(isAppRole);
      setRole(pickHighestRole(roles));
      setAccessLoading(false);
    })();

    return () => {
      active = false;
    };
  }, [session?.user.id]);

  return {
    loading: loading || accessLoading,
    session,
    user: session?.user ?? null,
    profile,
    role,
  };
}

function pickHighestRole(roles: AppRole[]): AppRole | null {
  const order: AppRole[] = ["administrador", "prevencionista", "supervisor", "auditor"];
  return order.find((candidate) => roles.includes(candidate)) ?? null;
}
