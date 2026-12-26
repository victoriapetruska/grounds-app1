# Grounds for Shops: setup

The shop owner portal lives at `docs/owners/` and is served at
**https://joingrounds.app/owners/**. Your review page is **/owners/admin.html**.
Data lives in Supabase. App users' data stays in CloudKit, as before.

## 1. Create the Supabase project

1. Sign up at supabase.com and create a project named `grounds`. Pick the region nearest your users
   (e.g. East US) and save the database password in your password manager.
2. Open **SQL Editor → New query**, paste all of `supabase/schema.sql`, and click **Run**.
   It should say "Success. No rows returned".

## 2. Sign-in emails

Owners sign in with a link emailed to them (no passwords).

1. **Authentication → URL Configuration**
   - Site URL: `https://joingrounds.app/owners/`
   - Redirect URLs: add `https://joingrounds.app/owners/` and `https://joingrounds.app/owners/admin.html`
2. **Custom email sender (required before real owners sign up).** Supabase's built-in sender only
   delivers to your own team's addresses, and only a few an hour. Use a free sender such as Resend:
   - Create a Resend account, add the domain `joingrounds.app`, and add the DNS records it shows to your
     domain registrar.
   - In Supabase: **Authentication → Emails → SMTP Settings**: turn on custom SMTP and paste Resend's host,
     port, username and API key. Sender: `Grounds <hello@joingrounds.app>`.
3. Optional: **Authentication → Emails → Templates → Magic Link**: subject "Your Grounds sign-in link".

## 3. Connect the website

**Project Settings → API Keys**: copy the **Project URL** and the **publishable** key (`sb_publishable_…`,
or "anon public" on older projects) into `docs/owners/config.js`. Both are meant to be public. **Never** put
the `service_role` / secret key in the website or the app.

## 4. Make yourself the admin

1. Go to https://joingrounds.app/owners/admin.html and sign in with your email once.
   It will say "Not an admin". That's expected.
2. In **SQL Editor**, run (with your email):

   ```sql
   insert into public.admins (user_id)
   select id from auth.users where email = 'YOUR-EMAIL-HERE';
   ```
3. Reload the admin page.

## 5. Optional: shop search on the claim form

Without this, owners paste their shop's Google place ID by hand. With it, they type the name and pick it.

In Google Cloud (same project as the app): enable **Maps JavaScript API**, then **Credentials → Create API
key**. Restrict it to **Websites** → `https://joingrounds.app/*`, and to the APIs **Maps JavaScript API**
and **Places API (New)**. Put it in `googleMapsKey` in `config.js`. Use a *new* key, not the app's.

## Reviewing claims

On the admin page, open the shop in Google Maps, call the number listed there, and ask for the person who
filed the claim. Approve or reject (owners see your reason). After a decision, email the owner using the link
on the claim; there are no automatic emails yet.

## Good to know

- **Free plan pauses** a project after a week with no activity. Once the app reads offers it stays active;
  before launch, open the admin page now and then, or unpause it from the dashboard.
- **Security** is enforced by the database itself (`schema.sql`), so it holds even if someone bypasses the
  website. Owners can only edit shops they're approved for; the public can only read live offers and
  descriptions of approved shops; nobody can make themselves an admin.
- **Preview without a database:** run `python3 -m http.server` in `docs/` and open
  `http://localhost:8000/owners/?demo` (or `admin.html?demo`). It uses sample data and saves nothing.
