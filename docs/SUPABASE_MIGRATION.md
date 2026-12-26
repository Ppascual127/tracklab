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

## Important: live project status (verified 2026-12-26)

The connected project `track-lab` already exists and is active. It has migrations `20261212093100` and `20261226122148`, and the tables `profiles`, `categories` and `posts` with RLS enabled. It currently has 7 categories, 0 Supabase Auth users, 0 profiles and 0 posts. Its existing public Storage bucket is `post-images` (5 MB; JPEG/PNG/WebP/GIF). There is no private ZIP bucket and no Edge Function deployed yet.

**Do not apply `supabase/migrations/202612260001_init.sql` to the live project as an initial migration.** The current schema already exists and does not exactly match the draft download implementation: the live table uses `posts.file_url` and RPC `increment_download(post_id)`, while the draft function expects `register_mod_download` and `archive_path`. First reconcile the schema and add incremental migrations; do not recreate or overwrite existing tables/categories.

The following buckets describe the intended target architecture, not the current live state:
- `post-images`: public image delivery, admin-only uploads/changes, 5 MB limit (the current project already has this bucket).
- `mod-archives`: private ZIP storage, admin-only uploads/changes, signed download access only through the trusted Edge Function (not created yet).

## First administrator safety

The SQL preserves the current first-account-becomes-admin behaviour and prevents demoting the last administrator. This has an important security consequence: **keep public sign-ups disabled or invite-only until the owner's first account is registered**. Otherwise, an outsider could register first and become admin. Once the owner's account exists, public sign-up can be enabled if desired.

Role changes must call `public.set_profile_role(user_id, 'admin'|'user')`; never grant clients direct permission to update the `role` column.

## Target download behaviour (not deployed yet)

The intended design is for a trusted Edge Function named `download-mod` to validate the user's JWT, verify that the mod is approved and has a private archive, increment the counter exactly once, and create a short-lived signed URL with a server-only service-role key. The archive bucket must have no client SELECT policy, so users cannot bypass the counter by fetching an object directly. Never make the archive bucket public.

The checked-in function is a scaffold, not ready to deploy against the live project: its RPC/field names do not yet match the current database. Reconcile it with the live `increment_download(post_id)` and `posts.file_url` contract first. Configure only server-side secrets in the function and restrict CORS to the final site origin before production.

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

The repository is `Ppascual127/tracklab` (public); GitHub permissions now include admin and push. The definitive migration plan and preparation documents are committed on `main`. The complete application source has not yet been copied into this repository or converted to Supabase/static hosting. Base44's built-in GitHub sync is unavailable on the current Base44 plan (HTTP 402; Builder plan required), so the migration must be transferred through the available GitHub integration or another export route. The source app remains unchanged; preparation is isolated on the Base44 branch `tracklab-supabase-migration-prep`.