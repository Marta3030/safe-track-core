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

- Run cross-organization RLS tests (`supabase/tests/rls_cross_org.sql`) inside a `BEGIN ... ROLLBACK` transaction without modifying existing RLS policies; CI (`.github/workflows/rls-tests.yml` via `scripts/ci-rls.sh`) replays all migrations on an ephemeral Postgres container and asserts all 28 checks pass.
