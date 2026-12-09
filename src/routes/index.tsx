import { createFileRoute, redirect } from "@tanstack/react-router";
import { supabase } from "@/integrations/supabase/client";

export const Route = createFileRoute("/")({
  head: () => ({
    meta: [
      { title: "Acceso a la plataforma | Safety360 HSEQ" },
      { name: "description", content: "Accede a Safety360 HSEQ para gestionar la prevención y el seguimiento de accidentes e incidentes laborales." },
      { property: "og:title", content: "Acceso a la plataforma | Safety360 HSEQ" },
      { property: "og:description", content: "Accede a tu espacio de prevención y seguimiento en Safety360 HSEQ." },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary" },
    ],
  }),
  ssr: false,
  beforeLoad: async () => {
    const { data } = await supabase.auth.getUser();
    throw redirect({ to: data.user ? "/dashboard" : "/auth" });
  },
  component: () => null,
});
