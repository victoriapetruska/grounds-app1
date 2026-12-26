-- ════════════════════════════════════════════════════════════════════════════
-- Grounds for shop owners: database schema and security rules (Supabase)
--
-- Run once in Supabase › SQL Editor. Safe to keep in git: it holds no secrets.
--
-- Who can do what (enforced by Postgres row-level security, not by the website):
--   • Anyone (the iPhone app, signed out): read profiles and LIVE offers of
--     shops whose owner has been approved. Nothing else.
--   • A signed-in owner: manage their own owner record; claim shops; and only
--     once a claim is APPROVED, edit that shop's profile and offers.
--   • An admin (you): see every claim and approve or reject it; switch off any
--     offer. Admins are added by hand in the SQL editor, never through the site.
--
-- Shops are identified by their Google place ID, the one piece of Google data
-- Google's terms allow storing. Names/addresses on claims are only for review.
-- ════════════════════════════════════════════════════════════════════════════

-- ── Tables ──────────────────────────────────────────────────────────────────

create table public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table public.owners (
  id          uuid primary key references auth.users(id) on delete cascade,
  full_name   text not null check (char_length(btrim(full_name)) between 1 and 100),
  phone       text not null default '' check (char_length(phone) <= 40),
  email       text not null default '',   -- copied from the login by a trigger, for review
  created_at  timestamptz not null default now()
);

create type public.claim_status as enum ('pending', 'approved', 'rejected');

create table public.shop_claims (
  id            uuid primary key default gen_random_uuid(),
  owner_id      uuid not null references public.owners(id) on delete cascade,
  place_id      text not null check (char_length(place_id) between 5 and 300),
  shop_name     text not null check (char_length(btrim(shop_name)) between 1 and 200),
  shop_address  text not null default '' check (char_length(shop_address) <= 300),
  role          text not null default 'owner' check (role in ('owner', 'manager')),
  note          text not null default '' check (char_length(note) <= 1000),
  status        public.claim_status not null default 'pending',
  review_note   text not null default '' check (char_length(review_note) <= 1000),
  created_at    timestamptz not null default now(),
  reviewed_at   timestamptz
);
-- One approved owner per shop; one open claim per owner per shop.
create unique index shop_claims_one_approved on public.shop_claims (place_id) where status = 'approved';
create unique index shop_claims_one_open on public.shop_claims (owner_id, place_id) where status in ('pending', 'approved');

create table public.shop_profiles (
  place_id     text primary key check (char_length(place_id) between 5 and 300),
  description  text not null default '' check (char_length(description) <= 600),
  specialties  text[] not null default '{}' check (cardinality(specialties) <= 8),
  website      text not null default '' check (website = '' or website ~* '^https://[^ ]+$'),
  instagram    text not null default '' check (instagram ~ '^[A-Za-z0-9._]{0,30}$'),
  updated_at   timestamptz not null default now(),
  updated_by   uuid references auth.users(id) on delete set null
);

create table public.promotions (
  id          uuid primary key default gen_random_uuid(),
  place_id    text not null check (char_length(place_id) between 5 and 300),
  title       text not null check (char_length(btrim(title)) between 3 and 60),
  details     text not null default '' check (char_length(details) <= 300),
  starts_at   timestamptz not null default now(),
  ends_at     timestamptz not null,
  is_active   boolean not null default true,
  created_by  uuid references auth.users(id) on delete set null,
  created_at  timestamptz not null default now(),
  check (ends_at > starts_at),
  check (ends_at <= starts_at + interval '180 days')
);
create index promotions_place on public.promotions (place_id);

-- ── Helpers ─────────────────────────────────────────────────────────────────
-- SECURITY DEFINER so policies can ask these questions without recursing into
-- each other's row-level security.

create function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid())
$$;

create function public.owns_shop(pid text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from shop_claims
                 where place_id = pid and owner_id = auth.uid() and status = 'approved')
$$;

create function public.shop_is_claimed(pid text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from shop_claims where place_id = pid and status = 'approved')
$$;

-- ── Triggers ────────────────────────────────────────────────────────────────

-- Owners: the email always comes from the login, never from what the site sends.
create function public.stamp_owner() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.id <> old.id then
    raise exception 'An owner record cannot change hands';
  end if;
  new.email := coalesce((select email from auth.users where id = new.id), '');
  return new;
end $$;
create trigger owners_stamp before insert or update on public.owners
  for each row execute function public.stamp_owner();

-- Claims: owners can only file them as pending; only admins change the outcome.
create function public.guard_claim() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.owner_id    := auth.uid();
    new.status      := 'pending';
    new.review_note := '';
    new.reviewed_at := null;
  elsif tg_op = 'UPDATE' then
    if not is_admin() then
      raise exception 'Only Grounds can review claims';
    end if;
    if new.owner_id <> old.owner_id or new.place_id <> old.place_id then
      raise exception 'A claim''s owner and shop cannot change';
    end if;
    if new.status is distinct from old.status then
      new.reviewed_at := now();
    end if;
  end if;
  return new;
end $$;
create trigger shop_claims_guard before insert or update on public.shop_claims
  for each row execute function public.guard_claim();

create function public.stamp_profile() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end $$;
create trigger shop_profiles_stamp before insert or update on public.shop_profiles
  for each row execute function public.stamp_profile();

-- Offers: record who made them, keep the shop fixed, and cap live offers at 3.
create function public.guard_promotion() returns trigger
language plpgsql security definer set search_path = public as $$
declare live int;
begin
  if tg_op = 'INSERT' then
    new.created_by := auth.uid();
  elsif new.place_id <> old.place_id then
    raise exception 'An offer cannot move to another shop';
  end if;
  if new.is_active and new.ends_at > now() then
    select count(*) into live from promotions
     where place_id = new.place_id and is_active and ends_at > now()
       and id <> coalesce(new.id, gen_random_uuid());
    if live >= 3 then
      raise exception 'A shop can have at most 3 active offers';
    end if;
  end if;
  return new;
end $$;
create trigger promotions_guard before insert or update on public.promotions
  for each row execute function public.guard_promotion();

-- ── Row-level security ──────────────────────────────────────────────────────

alter table public.admins        enable row level security;
alter table public.owners        enable row level security;
alter table public.shop_claims   enable row level security;
alter table public.shop_profiles enable row level security;
alter table public.promotions    enable row level security;

-- admins: you can see whether you are one; nobody can add themselves.
create policy "see own admin row" on public.admins
  for select to authenticated using (user_id = auth.uid());

-- owners
create policy "owner reads self" on public.owners
  for select to authenticated using (id = auth.uid() or is_admin());
create policy "owner creates self" on public.owners
  for insert to authenticated with check (id = auth.uid());
create policy "owner updates self" on public.owners
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- shop_claims
create policy "claims: read own, admin reads all" on public.shop_claims
  for select to authenticated using (owner_id = auth.uid() or is_admin());
create policy "claims: file own" on public.shop_claims
  for insert to authenticated with check (true);   -- trigger forces owner and status
create policy "claims: admin reviews" on public.shop_claims
  for update to authenticated using (is_admin()) with check (is_admin());
create policy "claims: withdraw own pending" on public.shop_claims
  for delete to authenticated using (owner_id = auth.uid() and status = 'pending');

-- shop_profiles: public for claimed shops; editable only by the approved owner.
create policy "profiles: public for claimed shops" on public.shop_profiles
  for select to anon, authenticated using (shop_is_claimed(place_id) or is_admin());
create policy "profiles: owner creates" on public.shop_profiles
  for insert to authenticated with check (owns_shop(place_id));
create policy "profiles: owner edits" on public.shop_profiles
  for update to authenticated using (owns_shop(place_id)) with check (owns_shop(place_id));

-- promotions: the public sees only live offers of claimed shops.
create policy "offers: public sees live" on public.promotions
  for select to anon, authenticated
  using (shop_is_claimed(place_id) and is_active and now() between starts_at and ends_at);
create policy "offers: owner and admin see all of theirs" on public.promotions
  for select to authenticated using (owns_shop(place_id) or is_admin());
create policy "offers: owner creates" on public.promotions
  for insert to authenticated with check (owns_shop(place_id));
create policy "offers: owner or admin edits" on public.promotions
  for update to authenticated
  using (owns_shop(place_id) or is_admin()) with check (owns_shop(place_id) or is_admin());
create policy "offers: owner deletes" on public.promotions
  for delete to authenticated using (owns_shop(place_id));

-- ── Grants (row-level security above decides which rows) ───────────────────

grant usage on schema public to anon, authenticated;
grant select on public.shop_profiles, public.promotions to anon;
grant select on public.admins to authenticated;
grant select, insert, update on public.owners to authenticated;
grant select, insert, update, delete on public.shop_claims, public.shop_profiles, public.promotions to authenticated;
grant execute on function public.is_admin(), public.owns_shop(text), public.shop_is_claimed(text) to anon, authenticated;
