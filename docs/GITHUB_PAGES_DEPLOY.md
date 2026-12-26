# GitHub Pages deployment target

GitHub Pages is static hosting. It cannot run TanStack Start server functions or Base44 backend calls.

## Required frontend changes before deployment

- Convert the app to a Vite SPA/static client app.
- Remove all runtime imports from `@base44/sdk` and all calls to Base44 server functions.
- Use only the Supabase project URL and anon/publishable key in browser code. These are public client credentials; database and Storage security must come from RLS and Storage policies.
- Never expose Supabase service-role keys, Discord webhook URLs or private tokens in `VITE_*` variables.
- Set the Vite base path to `/tracklab/` for the project Pages URL.
- Configure TanStack Router's basepath to `/tracklab` and ensure direct navigation to nested routes works (GitHub Pages SPA fallback may require a 404.html redirect shim).
- Add a GitHub Actions workflow to install, build and publish `dist` to Pages.
- Add a smoke test for the home page and nested category/mod routes.

## Secrets / variables

Public build variables:
- `VITE_SUPABASE_URL`
- `VITE_SUPABASE_ANON_KEY` (or Supabase publishable key, depending on project settings)

Never put the service-role key in the frontend or Git history.

## Cutover

Keep the existing Base44 site live until the replacement passes login, role checks, admin CRUD, image upload, private archive upload, signed download and atomic download counter tests.