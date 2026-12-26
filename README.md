# TrackLab

Kart Racing Pro Mods — migration preparation from Base44 to Supabase.

## Current status
- Supabase OAuth connector is authorized in the Base44 workspace.
- The migration schema, Storage policies and secure download Edge Function are prepared under `supabase/`.
- This repository contains the migration preparation only. The existing Base44 frontend has **not** yet been converted to a static Supabase client.
- GitHub Pages deployment is not ready until the frontend migration and end-to-end tests are complete.

## Definitive migration plan
See [`docs/PLAN_DE_MIGRACION_DEFINITIVO.md`](docs/PLAN_DE_MIGRACION_DEFINITIVO.md) for the verified project state, all migration phases, security checks, testing gates, custom-domain setup and Base44 exit criteria.

## Supabase setup
1. Open the intended Supabase project and confirm its project reference.
2. Review `docs/SUPABASE_MIGRATION.md` before applying the SQL.
3. **Do not apply the draft initial migration to the existing `track-lab` project.** The live project already has migrations and tables; reconcile the schema and create incremental migrations first.
4. Deploy the `download-mod` Edge Function and configure its server-side secrets.
5. Keep public sign-up disabled/invite-only until the owner's first account is registered; the first account becomes admin.

## Important
Never commit the Supabase service-role key, access tokens, or other secrets. The frontend may use only the public anon/publishable key with RLS enabled.

See `docs/GITHUB_PAGES_DEPLOY.md` for the remaining static-hosting work.
