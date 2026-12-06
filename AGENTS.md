<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

## Testing Rules

- Run RLS checks (`supabase/tests/rls_structure_check.sql`, `supabase/tests/rls_cross_org.sql`, `supabase/tests/rls_authz_escalation.sql`, and `supabase/tests/rls_authz_inactive_user.sql` inside `BEGIN ... ROLLBACK`) without modifying existing RLS policies; CI (`.github/workflows/rls-tests.yml` via `scripts/ci-rls.sh`) replays all migrations on an ephemeral Postgres container and asserts structural invariants, 28 cross-org checks, 15 role/membership authz checks, and 26 inactive-user authz checks pass.
