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

- Run the dedicated active-account Storage suite for all existing roles with authenticated own-organization upload/read/delete and privileged deletion readback inside BEGIN/ROLLBACK; positive tests detect accidental denial without changing policies.

- Run Storage cross-organization tests in both directions with active administrators, own-organization controls and privileged readback inside BEGIN/ROLLBACK; this detects isolation regressions without changing policies or persisting evidence fixtures.

- Run the dedicated Storage inactive-account suite inside BEGIN/ROLLBACK with active-account positive controls and identical claims after persisted deactivation; this verifies access revocation without changing policies or leaving test files.

- Authorization must check persisted active-account status through non-recursive security-definer helpers and restrictive RLS gates; this blocks self/owner paths without widening or replacing existing organization/role policies.
- The inactive-account suite extends the original 26 assertions to 50, including self/owner paths, Storage and protected RPCs; CI must keep running all 28 cross-org and 15 escalation assertions as well.

- Run RLS checks (`supabase/tests/rls_structure_check.sql`, `supabase/tests/rls_cross_org.sql`, `supabase/tests/rls_authz_escalation.sql`, and `supabase/tests/rls_authz_inactive_user.sql` inside `BEGIN ... ROLLBACK`) without modifying existing RLS policies; CI (`.github/workflows/rls-tests.yml` via `scripts/ci-rls.sh`) replays all migrations on an ephemeral Postgres container and asserts structural invariants, 28 cross-org checks, 15 role/membership authz checks, and 26 inactive-user authz checks pass.
