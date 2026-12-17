-- T-Presta — sauvegarde du schéma et des fonctions Supabase.
-- À exécuter dans l'éditeur SQL d'un projet Supabase (vide) pour recréer la base.
-- Les comptes admin sont ensuite à recréer (voir README) ou à restaurer depuis une sauvegarde.

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.admins (
  id uuid primary key default gen_random_uuid(),
  email text not null unique,
  password_hash text not null,
  label text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.admin_sessions (
  token uuid primary key default gen_random_uuid(),
  admin_id uuid not null references public.admins(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '12 hours')
);

create table if not exists public.accounts (
  id text primary key,
  prenom text not null,
  nom text not null,
  email text not null unique,
  code_pin text not null,
  mot_de_passe text not null default '',
  code_activation text not null default '',
  solde numeric not null default 0,
  devise text not null default 'EUR',
  pays text not null default '',
  langue text not null default 'fr',
  iban text not null default '',
  bic text not null default '',
  card_number text not null default '',
  card_expiry text not null default '',
  card_cvv text not null default '',
  created_at timestamptz not null default now(),
  owner_admin_id uuid references public.admins(id)
);

create table if not exists public.transactions (
  id text primary key,
  user_id text not null,
  type text not null,
  montant numeric not null,
  beneficiaire text not null default '',
  raison text not null default '',
  statut text not null default 'completed',
  fail_at timestamptz,
  refunded boolean not null default false,
  refund_of text,
  created_at timestamptz not null default now(),
  updated_at timestamptz
);
create index if not exists transactions_user_id_idx on public.transactions(user_id);

alter table public.admins enable row level security;
alter table public.admin_sessions enable row level security;
alter table public.accounts enable row level security;
alter table public.transactions enable row level security;

revoke all on public.admins, public.admin_sessions, public.accounts, public.transactions from anon, authenticated;

-- Fonctions RPC : voir les définitions complètes dans le projet Supabase (Database > Functions)
-- ou dans l'historique du dépôt. Liste : tp_login, tp_get_account, tp_transactions,
-- tp_transfer, tp_settle (client) et tp_admin_auth, tp_admin_login, tp_admin_me,
-- tp_admin_logout, tp_list_accounts, tp_create_account, tp_add_transaction, tp_reset (admin).
-- tp_admin_auth doit rester révoquée : revoke execute on function public.tp_admin_auth(text) from public, anon, authenticated;
