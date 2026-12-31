create table if not exists private.partner_access_grants (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  token_hash text not null unique,
  status text not null default 'PENDING' check (status in ('PENDING','ACCEPTED','REVOKED','EXPIRED')),
  created_by uuid not null references auth.users(id) on delete restrict,
  accepted_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_at timestamptz
);

create index if not exists partner_access_grants_email_idx
  on private.partner_access_grants (lower(email));

create index if not exists partner_access_grants_status_idx
  on private.partner_access_grants (status);

revoke all on private.partner_access_grants from anon, authenticated;
