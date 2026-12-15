-- ============================================================================
-- AgriSetu - Smart Agricultural Procurement Platform
-- Complete Supabase PostgreSQL Schema, Indexes, Storage & Row Level Security
-- ============================================================================

-- 1. Profiles table (linked 1:1 to auth.users)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  email text not null,
  phone text not null,
  role text not null check (role in ('farmer', 'centre_operator')),
  village_or_city text default '',
  district text default '',
  state text default '',
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- 2. Procurement Centres table
create table if not exists public.procurement_centres (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references public.profiles(id) on delete set null,
  name text not null,
  location text not null,
  district text not null,
  state text not null,
  phone text not null default '',
  capacity_kg numeric(12, 2) not null default 100000 check (capacity_kg > 0),
  accepted_crops text[] not null default array['Wheat', 'Paddy (Rice)', 'Maize', 'Soybean', 'Mustard'],
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.procurement_centres enable row level security;

-- 3. Crop Submissions table
create table if not exists public.crop_submissions (
  id uuid primary key default gen_random_uuid(),
  farmer_id uuid not null references public.profiles(id) on delete cascade,
  centre_id uuid not null references public.procurement_centres(id) on delete restrict,
  crop_type text not null,
  quantity_kg numeric(12, 2) not null check (quantity_kg > 0),
  expected_price_per_kg numeric(10, 2) not null check (expected_price_per_kg > 0),
  approved_price_per_kg numeric(10, 2),
  total_amount numeric(14, 2) generated always as (
    round(quantity_kg * coalesce(approved_price_per_kg, expected_price_per_kg), 2)
  ) stored,
  status text not null default 'Pending' check (status in ('Pending', 'Approved', 'Rejected', 'Completed')),
  quality_grade text default 'Standard FAQ',
  image_url text,
  notes text default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.crop_submissions enable row level security;

-- 4. Transactions / Payments table
create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null unique references public.crop_submissions(id) on delete cascade,
  farmer_id uuid not null references public.profiles(id) on delete cascade,
  centre_id uuid not null references public.procurement_centres(id) on delete restrict,
  amount numeric(14, 2) not null check (amount >= 0),
  status text not null default 'Pending' check (status in ('Pending', 'Paid')),
  reference_no text,
  receipt_url text,
  paid_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.transactions enable row level security;

-- 5. Indexes for query & RLS performance
create index if not exists idx_procurement_centres_owner on public.procurement_centres(owner_id);
create index if not exists idx_crop_submissions_farmer on public.crop_submissions(farmer_id);
create index if not exists idx_crop_submissions_centre on public.crop_submissions(centre_id);
create index if not exists idx_crop_submissions_status on public.crop_submissions(status);
create index if not exists idx_transactions_farmer on public.transactions(farmer_id);
create index if not exists idx_transactions_centre on public.transactions(centre_id);

-- 6. Auto-update updated_at trigger (locked search_path)
create or replace function public.set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_crop_submissions_updated_at on public.crop_submissions;
create trigger trg_crop_submissions_updated_at
  before update on public.crop_submissions
  for each row execute function public.set_updated_at();

-- 7. Row Level Security (RLS) Policies
-- Profiles: users read/update own profile; centre operators can read farmer contact info for their centre's submissions
create policy "profiles_select_own_or_centre_farmer"
  on public.profiles for select
  to authenticated
  using (
    (select auth.uid()) = id
    or exists (
      select 1
      from public.crop_submissions cs
      join public.procurement_centres pc on pc.id = cs.centre_id
      where cs.farmer_id = profiles.id
        and pc.owner_id = (select auth.uid())
    )
  );

create policy "profiles_insert_own"
  on public.profiles for insert
  to authenticated
  with check ((select auth.uid()) = id);

create policy "profiles_update_own"
  on public.profiles for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- Procurement Centres: anyone can view active centres; owners manage their own centre
create policy "centres_select_active"
  on public.procurement_centres for select
  to anon, authenticated
  using (is_active = true or (select auth.uid()) = owner_id);

create policy "centres_insert_owner"
  on public.procurement_centres for insert
  to authenticated
  with check ((select auth.uid()) = owner_id);

create policy "centres_update_owner"
  on public.procurement_centres for update
  to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

-- Crop Submissions: farmers view/create own (Pending only); centre operators view/update submissions sent to their centre
create policy "submissions_select_farmer_or_centre"
  on public.crop_submissions for select
  to authenticated
  using (
    (select auth.uid()) = farmer_id
    or exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  );

create policy "submissions_insert_farmer"
  on public.crop_submissions for insert
  to authenticated
  with check (
    (select auth.uid()) = farmer_id
    and status = 'Pending'
  );

create policy "submissions_update_farmer_pending_or_centre"
  on public.crop_submissions for update
  to authenticated
  using (
    ((select auth.uid()) = farmer_id and status = 'Pending')
    or exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  )
  with check (
    ((select auth.uid()) = farmer_id and status = 'Pending')
    or exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  );

-- Transactions: farmers & centre operators can read; centre operators create/update payouts for their centre
create policy "transactions_select_farmer_or_centre"
  on public.transactions for select
  to authenticated
  using (
    (select auth.uid()) = farmer_id
    or exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  );

create policy "transactions_insert_centre_owner"
  on public.transactions for insert
  to authenticated
  with check (
    exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  );

create policy "transactions_update_centre_owner"
  on public.transactions for update
  to authenticated
  using (
    exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1 from public.procurement_centres pc
      where pc.id = centre_id and pc.owner_id = (select auth.uid())
    )
  );

-- 8. Supabase Storage Bucket & Policies (crop-images)
insert into storage.buckets (id, name, public)
values ('crop-images', 'crop-images', true)
on conflict (id) do nothing;

create policy "crop_images_select"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'crop-images');

create policy "crop_images_insert_own_folder"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'crop-images'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

create policy "crop_images_update_own_folder"
  on storage.objects for update
  to authenticated
  using (
    bucket_id = 'crop-images'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

-- 9. Seed initial Procurement Centres so newly registered farmers can select hubs immediately
insert into public.procurement_centres (name, location, district, state, phone, capacity_kg, accepted_crops)
values
  ('Khanna Grain Procurement Hub', 'GT Road, Mandi Yard', 'Ludhiana', 'Punjab', '+91 98150 11223', 250000, array['Wheat', 'Paddy (Rice)', 'Maize']),
  ('Karnal Agro Mandi Centre', 'Sector 12 Grain Market', 'Karnal', 'Haryana', '+91 98120 44556', 180000, array['Wheat', 'Paddy (Rice)', 'Mustard']),
  ('Sehore Krishi Kendra', 'Bhopal Naka Road', 'Sehore', 'Madhya Pradesh', '+91 94250 77889', 150000, array['Wheat', 'Soybean', 'Gram (Chana)'])
on conflict do nothing;
