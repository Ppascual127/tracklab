# TrackLab Supabase migration notes

## What was inspected

Source app: **Kart Racing Pro Mods** (Base44 app ID `6b0b06e915d5ece33df73860`).

Verified application stack:
- TanStack Start + React 19 + JavaScript.
- The current application is a server-rendered/full-stack app.
- It uses Base44 SDK for authentication, entity access and file storage.
- The app's current backend has server functions for categories, posts, role changes, publishing and signed archive downloads.

Verified data currently in Base44:
- 7 categories: Circuits, Karts, Engines, Dashes, Suits, Helmets, Helmet paints.
- 2 users: 1 admin and 1 standard user.
- 1 post: "Coming soon" in Karts; it has no archive file and zero downloads.
- The production build and ESLint both passed in the source app.

## Files and buckets

Apply `supabase/migrations/202612260001_init.sql` to a new Supabase project.

Buckets created:
- `mod-images`: public image delivery, admin-only uploads/changes, 5 MB limit.
- `mod-archives`: private ZIP storage, admin-only uploads/changes, 50 MB limit. Signed download access is limited to authenticated users and approved mods.

## First administrator safety

The SQL preserves the current first-account-becomes-admin behaviour and prevents demoting the last administrator. This has an important security consequence: **keep public sign-ups disabled or invite-only until the owner's first account is registered**. Otherwise, an outsider could register first and become admin. Once the owner's account exists, public sign-up can be enabled if desired.

Role changes must call `public.set_profile_role(user_id, 'admin'|'user')`; never grant clients direct permission to update the `role` column.

## Download behaviour

The `register_mod_download(uuid)` RPC increments the count atomically and returns the private Storage path. The frontend must call the trusted Edge Function `download-mod`; that function validates the user's JWT, runs the RPC as that user, then creates a 60-second signed URL with the server-only service-role key. The archive bucket has no client SELECT policy, so users cannot bypass the counter by fetching an object directly. Never make the archive bucket public.

Deploy `supabase/functions/download-mod/index.ts` with the Supabase CLI. Configure `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` as function secrets (never expose the service-role key in the browser). Before production, replace the function's permissive CORS origin with the final site origin.

## Important implementation work still required

This migration file creates the data layer, not a finished replacement frontend. The app code still needs to:
1. Replace `@base44/sdk` authentication with `@supabase/supabase-js`.
2. Replace Base44 entity reads/writes with Supabase queries and RPCs.
3. Replace Base44 public/private uploads with the two Storage buckets.
4. Route ZIP downloads through `supabase/functions/download-mod/index.ts`; do not create a client-side Storage SELECT policy for `mod-archives`.
5. Replace server-side Discord webhook access with a trusted server/Worker secret if Discord notifications are retained.
6. Convert TanStack Start server routes/functions into a static client-rendered app (or choose a host that runs a server). GitHub Pages cannot run the current TanStack Start server functions.
7. Add the correct GitHub Pages base path `/tracklab/`, SPA route fallback and deploy workflow.
8. Test all RLS policies and the full login/admin/upload/download flow before cutover.

## Existing data migration

The Base44 data IDs are not Supabase UUIDs. Import categories by their unique slugs, then map each old `category_id` to the new Supabase category UUID. Import the post fields without changing their meaning. The current "Coming soon" post has no archive to migrate. Do not copy Base44 private file URIs as though they were Supabase Storage paths; upload the actual files and store their new object paths.

## GitHub status

The repository is `Ppascual127/tracklab`. The GitHub connector can read repository metadata and reports admin/push permission, but its Contents API writes currently return HTTP 403 `Resource not accessible by integration`. Base44's built-in GitHub sync is also unavailable on the current Base44 plan (HTTP 402; Builder plan required). The source app remains unchanged; migration preparation is isolated on a private Base44 branch named `tracklab-supabase-migration-prep`.