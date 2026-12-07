import type { ReactNode } from "react";
import { CircleAlert } from "lucide-react";
import { AppLayout } from "@/components/layout/AppLayout";
import { useSession } from "@/hooks/use-session";
import { Skeleton } from "@/components/ui/skeleton";

type ModulePageProps = {
  title: string;
  subtitle?: string | undefined;
  children: ReactNode;
};

type AccessSetupNoticeProps = {
  missingOrganization: boolean;
  missingRole: boolean;
};

function AccessSetupNotice({ missingOrganization, missingRole }: AccessSetupNoticeProps) {
  return (
    <section
      role="alert"
      aria-labelledby="access-setup-title"
      className="surface-card mx-auto max-w-2xl p-6 md:p-8"
    >
      <span className="flex h-11 w-11 items-center justify-center rounded-lg bg-destructive/10 text-destructive">
        <CircleAlert className="h-5 w-5" aria-hidden />
      </span>
      <h2 id="access-setup-title" className="mt-4 text-xl font-semibold">
        Configuración de acceso pendiente
      </h2>
      <p className="mt-2 text-sm leading-relaxed text-muted-foreground md:text-base">
        Tu cuenta todavía no puede mostrar información porque falta completar su configuración:
      </p>
      <ul className="mt-4 list-disc space-y-2 pl-5 text-sm font-medium">
        {missingOrganization && <li>No tienes una empresa asignada.</li>}
        {missingRole && <li>No tienes un rol asignado.</li>}
      </ul>
      <p className="mt-5 border-t border-border pt-5 text-sm leading-relaxed text-muted-foreground">
        Un administrador debe completar estas asignaciones. Después, recarga esta página o vuelve a
        iniciar sesión para acceder a los datos de tu organización.
      </p>
    </section>
  );
}

/** Envoltorio de página autenticada: resuelve sesión, perfil y rol real. */
export function ModulePage({ title, subtitle, children }: ModulePageProps) {
  const { loading, user, profile, role } = useSession();

  const userName = profile?.full_name?.trim() || user?.email || "Usuario";
  const email = user?.email ?? "";
  const missingOrganization = !profile?.organization_id;
  const missingRole = role === null;
  const accessPending = Boolean(user) && (missingOrganization || missingRole);

  return (
    <AppLayout title={title} subtitle={subtitle} role={role} userName={userName} email={email}>
      {loading ? (
        <div className="space-y-4">
          <Skeleton className="h-24 w-full rounded-xl" />
          <Skeleton className="h-64 w-full rounded-xl" />
        </div>
      ) : accessPending ? (
        <AccessSetupNotice missingOrganization={missingOrganization} missingRole={missingRole} />
      ) : (
        children
      )}
    </AppLayout>
  );
}
