# Base44 → Supabase field map

This map is based on the actual source schemas in `base44/entities/` and the current `src/lib/server-fns.js`.

| Base44 source | Supabase target | Migration note |
|---|---|---|
| `Category.id` | `categories.id` | Generate a new UUID; preserve relationships by matching `slug`. |
| `Category.name` | `categories.name` | Preserve exact category name. |
| `Category.slug` | `categories.slug` | Unique key for matching old category IDs to new UUIDs. |
| `Category.description` | `categories.description` | Preserve text. |
| `Category.order` | `categories.sort_order` | Numeric order. |
| `Post.id` | `mods.id` | Generate a new UUID; keep an old-ID → new-ID mapping during import if needed. |
| `Post.title` | `mods.title` | Preserve text. |
| `Post.category_id` | `mods.category_id` | Resolve through the category slug map; do not copy Base44 IDs. |
| `Post.category_name` | `mods.category_name` | Preserve as a denormalized display snapshot. |
| `Post.version` | `mods.version` | Empty string allowed. |
| `Post.status` | `mods.status` | Only `approved` and `not_installable` are valid. |
| `Post.description` | `mods.description` | Preserve text; current form requires 20–1000 characters. |
| `Post.requirements` | `mods.requirements` | Empty string allowed. |
| `Post.install_steps` | `mods.install_steps` | Empty string allowed. |
| `Post.main_image` | `mods.main_image` | Re-upload image to `mod-images`; store new public URL. |
| `Post.main_image_alt` | `mods.main_image_alt` | Preserve accessibility text. |
| `Post.gallery[]` | `mods.gallery[]` | Re-upload each image; store new public URLs. |
| `Post.gallery_alts[]` | `mods.gallery_alts[]` | Keep index alignment with gallery. |
| `Post.author_name` | `mods.author_name` | Preserve display name. |
| `Post.file_uri` | `mods.archive_path` | Re-upload actual ZIP into private `mod-archives`; old URI is not a Supabase object path. |
| `Post.file_name` | `mods.file_name` | Preserve original filename. |
| `Post.file_size` | `mods.file_size` | Preserve byte count. |
| `Post.downloads` | `mods.downloads` | Preserve count; future increments use atomic RPC. |
| Base44 `User.id` | `auth.users.id` / `profiles.id` | Supabase Auth users must be created separately; never copy Base44 auth IDs as Supabase UUIDs. |
| Base44 `User.role` | `profiles.role` | Preserve admin/user roles through a verified user/email mapping, not by guessing. |

## Current live data snapshot

At the time of this audit:
- 7 categories exist and match the seed list in the SQL migration.
- 2 Base44 users exist (one admin, one standard user).
- 1 mod/post exists: `Coming soon`, category `Karts`, status `not_installable`, zero downloads, no ZIP archive.

## Known correctness/security gaps in the current Base44 implementation

These are migration targets, not changes made to the live app:
1. Download count uses read-then-write, so simultaneous downloads can overwrite each other's increments. The new RPC uses one atomic SQL update.
2. Last-admin demotion is checked in application code before the update; concurrent role changes can race. The new RPC uses a transaction-scoped advisory lock.
3. First-admin bootstrap and initial category/post seeding use count-then-create sequences; concurrent first logins can race. The new SQL trigger serializes initial profile creation. Category seeding uses unique slugs and `ON CONFLICT DO NOTHING`.
4. The current Base44 app requires sign-in for ZIP downloads. The replacement keeps that requirement and stores ZIPs in a private bucket.

## Data migration order

1. Export category rows and create a slug → new UUID map.
2. Create Supabase Auth users / invite the intended users, then map their verified email addresses to profiles.
3. Preserve the current admin assignment explicitly. If using the first-account bootstrap, create the owner's account before enabling public sign-up.
4. Re-upload main images and gallery images into `mod-images`.
5. Re-upload ZIP archives into `mod-archives`; update `archive_path`, `file_name`, and `file_size`.
6. Import mods after categories and user profiles exist.
7. Compare counts, statuses, images, archive paths and download totals before cutover.