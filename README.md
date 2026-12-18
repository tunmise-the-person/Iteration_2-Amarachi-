# STUDY GROUP

A responsive Next.js application foundation for a collaborative academic accountability platform.

## What's implemented in this build

- Public landing page and the STUDY GROUP brand direction.
- Responsive student dashboard concept (still contains demonstration data).
- Email/password registration and sign-in screens connected to Supabase Auth.
- Supabase SSR browser/server clients, auth callback route and middleware protection for `/dashboard`.
- Initial PostgreSQL migration for student profiles, accountability groups, study rooms, goal hierarchy and edit history, room chat/resources, meeting proposals/confirmations and notifications.
- Database-side RPCs for partnership requests/acceptance, accountability-group creation, private-room invitations, public-room join requests/approval and meeting proposals/confirmations.
- RLS policies to protect private room content, group goals and student-owned data.

## Run locally

1. Install Node.js 18+.
2. Copy `.env.example` to `.env.local`.
3. Create a Supabase project at https://supabase.com and add its Project URL and anon/publishable key to `.env.local`.
4. In Supabase SQL Editor, run `supabase/migrations/001_initial_schema.sql`.
5. In Supabase Authentication settings, configure your site URL (for local development: `http://localhost:3000`) and add `http://localhost:3000/auth/callback` as an allowed redirect URL.
6. Run `npm install` and `npm run dev`.
7. Visit `http://localhost:3000`, then create an account.

## Product rules encoded in the database

- Accountability groups: 4 members maximum including creator; each student can belong to at most 2 groups. Group creation is performed through a transaction-scoped, advisory-lock RPC to protect the limits during concurrent requests.
- Study rooms: 8 active members maximum; private by default; public-room requests require organiser approval.
- Accountability groups and study rooms remain separate memberships. Group creation only permits students with an accepted partnership relationship.
- Monthly goals have weekly children; weekly goals have daily children. Parent progress is recalculated from child completion.
- Goal title/description can be edited at most twice. Each edit is captured in `goal_edit_history`.
- Meeting confirmation threshold is `ceil(80% * active_members)`. The proposer is counted as confirming their own proposal.

## Current limitations / next implementation steps

This is a functional foundation, not yet a complete production product. The dashboard still uses mock content and local checkbox state. Next, connect the dashboard to authenticated profile and goal data, add profile onboarding, group and room management screens, realtime room chat, file uploads, meeting notifications and push notifications. Configure Supabase email delivery and production redirect URLs before launch. Run the migration in a test Supabase project and validate it before using real student data.

Never put a Supabase service-role key in browser code. Only the public anon/publishable key belongs in `NEXT_PUBLIC_` environment variables.
