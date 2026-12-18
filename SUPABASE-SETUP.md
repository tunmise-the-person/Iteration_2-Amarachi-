# Connect STUDY GROUP to Supabase

The `.env.local` file in this project has been pre-filled with the Project URL and Publishable key you supplied. It is excluded from Git by `.gitignore`.

## 1. Apply the database migration

1. Open your Supabase project: https://supabase.com/dashboard/project/hekdvnkxznllprtzuzqi
2. Open **SQL Editor** and choose **New query**.
3. Open `supabase/migrations/001_initial_schema.sql` from this project.
4. Copy the entire file into the SQL Editor and click **Run**.
5. Confirm that the query completes successfully. If Supabase reports an error, stop and share the exact error text; do not repeatedly rerun partial sections.

## 2. Configure authentication URLs

In **Authentication → URL Configuration**:
- Site URL (local development): `http://localhost:3000`
- Add Redirect URL: `http://localhost:3000/auth/callback`

For production, update the Site URL and add the deployed domain's `/auth/callback` URL later.

## 3. Run the application

Requires Node.js 18 or later.

```bash
npm install
npm run dev
```

Open `http://localhost:3000`, create a test student account, confirm the email if email confirmation is enabled, then sign in.

## Key safety notes

- `.env.local` contains only the public publishable key and project URL you provided. It is ignored by Git.
- Never put a Supabase secret/service-role key in a `NEXT_PUBLIC_` variable or share it in chat.
- The migration is a first-pass schema and must be tested in this Supabase project before real student data is entered. The dashboard still includes demonstration data; this step connects authentication, not every product feature.
