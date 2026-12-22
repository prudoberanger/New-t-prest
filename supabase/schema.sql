-- T-Presta — sauvegarde complète du schéma, des fonctions et des comptes admin.
-- À exécuter dans l'éditeur SQL d'un projet Supabase (vide) pour recréer la base.
-- Les comptes admin sont recréés avec leurs identifiants et leurs mots de passe
-- hachés en bcrypt (voir le fichier privé admins.json, hors dépôt, pour les mots de passe).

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
create index if not exists transactions_pending_idx on public.transactions(fail_at) where statut = 'en_cours';

alter table public.admins enable row level security;
alter table public.admin_sessions enable row level security;
alter table public.accounts enable row level security;
alter table public.transactions enable row level security;

revoke all on public.admins, public.admin_sessions, public.accounts, public.transactions from anon, authenticated;

-- ============================================================================
-- Fonctions RPC client
-- ============================================================================

CREATE OR REPLACE FUNCTION public.tp_login(p_email text, p_pin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.accounts; begin select * into a from public.accounts where lower(email) = lower(trim(p_email)) and code_pin = p_pin; if not found then return null; end if; return to_jsonb(a); end $function$;

CREATE OR REPLACE FUNCTION public.tp_get_account(p_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.accounts; begin perform public.tp_settle(); select * into a from public.accounts where id = p_id; if not found then return null; end if; return to_jsonb(a); end $function$;

CREATE OR REPLACE FUNCTION public.tp_transactions(p_user_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ begin perform public.tp_settle(); return coalesce((select jsonb_agg(to_jsonb(tx) order by tx.created_at desc) from public.transactions tx where tx.user_id = p_user_id), '[]'::jsonb); end $function$;

drop function if exists public.tp_transfer(text, numeric, text, text);
CREATE OR REPLACE FUNCTION public.tp_transfer(p_user_id text, p_montant numeric, p_beneficiaire text, p_raison text, p_code text default '')
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.accounts; v_amt numeric; v_tx public.transactions; v_id text; begin select * into a from public.accounts where id = p_user_id for update; if not found then return jsonb_build_object('error','no_account'); end if; if upper(regexp_replace(coalesce(p_code,''),'[^A-Za-z0-9]','','g')) = '' or upper(regexp_replace(coalesce(p_code,''),'[^A-Za-z0-9]','','g')) <> upper(regexp_replace(coalesce(a.code_activation,''),'[^A-Za-z0-9]','','g')) then return jsonb_build_object('error','bad_code'); end if; v_amt := coalesce(p_montant,0); if v_amt <= 0 then return jsonb_build_object('error','invalid_amount'); end if; if v_amt > a.solde then return jsonb_build_object('error','insufficient'); end if; update public.accounts set solde = solde - v_amt where id = a.id; v_id := 't'||to_char(now(),'YYMMDDHH24MISS')||substr(md5(random()::text),1,6); insert into public.transactions(id,user_id,type,montant,beneficiaire,raison,statut,fail_at,created_at) values (v_id, a.id, 'sortie', v_amt, coalesce(p_beneficiaire,''), coalesce(p_raison,''), 'en_cours', now() + interval '5 minutes', now()) returning * into v_tx; return jsonb_build_object('ok', true, 'transaction', to_jsonb(v_tx)); end $function$;

CREATE OR REPLACE FUNCTION public.tp_settle()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare r public.transactions; begin for r in select * from public.transactions where statut = 'en_cours' and fail_at is not null and fail_at <= now() and refunded = false for update loop update public.transactions set statut = 'echoue', updated_at = r.fail_at, refunded = true where id = r.id; update public.accounts set solde = solde + r.montant where id = r.user_id; insert into public.transactions(id,user_id,type,montant,beneficiaire,raison,statut,refund_of,created_at) values ('t'||to_char(now(),'YYMMDDHH24MISS')||substr(md5(random()::text),1,6), r.user_id, 'entree', r.montant, 'T-Presta', 'Virement échoué — remboursement', 'completed', r.id, r.fail_at); end loop; end $function$;

-- ============================================================================
-- Fonctions RPC admin
-- ============================================================================

CREATE OR REPLACE FUNCTION public.tp_admin_auth(p_token text)
 RETURNS admins
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; begin select ad.* into a from public.admin_sessions s join public.admins ad on ad.id = s.admin_id where s.token::text = coalesce(p_token,'') and s.expires_at > now(); if not found then raise exception 'Unauthorized' using errcode='28000'; end if; return a; end $function$;

CREATE OR REPLACE FUNCTION public.tp_admin_login(p_email text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; t uuid; begin select * into a from public.admins where lower(email) = lower(trim(p_email)); if not found or a.password_hash <> extensions.crypt(coalesce(p_password,''), a.password_hash) then return jsonb_build_object('error','Identifiants administrateur incorrects.'); end if; delete from public.admin_sessions where expires_at <= now(); insert into public.admin_sessions(admin_id) values (a.id) returning token into t; return jsonb_build_object('token', t::text, 'admin', jsonb_build_object('id', a.id, 'email', a.email, 'label', a.label)); end $function$;

CREATE OR REPLACE FUNCTION public.tp_admin_me(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; begin select ad.* into a from public.admin_sessions s join public.admins ad on ad.id = s.admin_id where s.token::text = coalesce(p_token,'') and s.expires_at > now(); if not found then return null; end if; return jsonb_build_object('id', a.id, 'email', a.email, 'label', a.label); end $function$;

CREATE OR REPLACE FUNCTION public.tp_admin_logout(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ begin delete from public.admin_sessions where token::text = coalesce(p_token,''); end $function$;

CREATE OR REPLACE FUNCTION public.tp_list_accounts(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; begin a := public.tp_admin_auth(p_token); return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at) from public.accounts x where x.owner_admin_id = a.id), '[]'::jsonb); end $function$;

CREATE OR REPLACE FUNCTION public.tp_gen_code()
 RETURNS text
 LANGUAGE sql
 VOLATILE
 SET search_path TO 'public', 'pg_temp'
AS $function$ select string_agg(substr(x.chars, (floor(random()*length(x.chars)))::int + 1, 1), '') from generate_series(1,14), (select 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789' as chars) x $function$;

CREATE OR REPLACE FUNCTION public.tp_create_account(p_token text, p_user jsonb, p_initial numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; u public.accounts; v_email text; v_id text; v_code text; begin a := public.tp_admin_auth(p_token); v_email := lower(trim(p_user->>'email')); if exists(select 1 from public.accounts where lower(email) = v_email) then return jsonb_build_object('error','Cet e-mail est déjà utilisé.'); end if; v_id := coalesce(nullif(p_user->>'id',''), 'u'||to_char(now(),'YYMMDDHH24MISS')||substr(md5(random()::text),1,5)); v_code := coalesce(nullif(btrim(coalesce(p_user->>'code_activation','')), ''), public.tp_gen_code()); insert into public.accounts(id,prenom,nom,email,code_pin,mot_de_passe,code_activation,solde,devise,pays,langue,iban,bic,card_number,card_expiry,card_cvv,created_at,owner_admin_id) values (v_id, p_user->>'prenom', p_user->>'nom', v_email, p_user->>'code_pin', coalesce(p_user->>'mot_de_passe',''), v_code, coalesce((p_user->>'solde')::numeric,0), coalesce(p_user->>'devise','EUR'), coalesce(p_user->>'pays',''), coalesce(p_user->>'langue','fr'), coalesce(p_user->>'iban',''), coalesce(p_user->>'bic',''), coalesce(p_user->>'card_number',''), coalesce(p_user->>'card_expiry',''), coalesce(p_user->>'card_cvv',''), coalesce((p_user->>'created_at')::timestamptz, now()), a.id) returning * into u; if coalesce(p_initial,0) > 0 then insert into public.transactions(id,user_id,type,montant,beneficiaire,raison,statut,created_at) values ('t'||to_char(now(),'YYMMDDHH24MISS')||substr(md5(random()::text),1,6), u.id, 'entree', p_initial, 'T-Presta', 'Dépôt initial', 'completed', now()); end if; return jsonb_build_object('user', to_jsonb(u)); end $function$;

CREATE OR REPLACE FUNCTION public.tp_regenerate_code(p_token text, p_user_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; u public.accounts; v_code text; begin a := public.tp_admin_auth(p_token); select * into u from public.accounts where id = p_user_id and owner_admin_id = a.id for update; if not found then return jsonb_build_object('error','Compte introuvable.'); end if; v_code := public.tp_gen_code(); update public.accounts set code_activation = v_code where id = u.id returning * into u; return jsonb_build_object('user', to_jsonb(u)); end $function$;

CREATE OR REPLACE FUNCTION public.tp_add_transaction(p_token text, p_tx jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; t public.transactions; begin a := public.tp_admin_auth(p_token); if not exists(select 1 from public.accounts where id = p_tx->>'user_id' and owner_admin_id = a.id) then raise exception 'Unauthorized' using errcode='28000'; end if; insert into public.transactions(id,user_id,type,montant,beneficiaire,raison,statut,fail_at,refunded,refund_of,created_at,updated_at) values (coalesce(nullif(p_tx->>'id',''), 't'||to_char(now(),'YYMMDDHH24MISS')||substr(md5(random()::text),1,6)), p_tx->>'user_id', p_tx->>'type', coalesce((p_tx->>'montant')::numeric,0), coalesce(p_tx->>'beneficiaire',''), coalesce(p_tx->>'raison',''), coalesce(nullif(p_tx->>'statut',''),'completed'), (p_tx->>'fail_at')::timestamptz, coalesce((p_tx->>'refunded')::boolean,false), p_tx->>'refund_of', coalesce((p_tx->>'created_at')::timestamptz, now()), (p_tx->>'updated_at')::timestamptz) returning * into t; return to_jsonb(t); end $function$;

CREATE OR REPLACE FUNCTION public.tp_reset(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ declare a public.admins; begin a := public.tp_admin_auth(p_token); delete from public.transactions where user_id in (select id from public.accounts where owner_admin_id = a.id); delete from public.accounts where owner_admin_id = a.id; end $function$;

-- tp_admin_auth est une fonction interne : elle ne doit pas être appelable par les clients.
revoke execute on function public.tp_admin_auth(text) from public, anon, authenticated;

-- ============================================================================
-- Passage automatique des virements « en cours » à « échoué » après 5 minutes,
-- même si personne n'est connecté : pg_cron appelle tp_settle() chaque seconde.
-- (tp_settle met updated_at et la date du remboursement à fail_at, l'heure exacte
-- des 5 minutes ; tp_get_account et tp_transactions l'appellent aussi à la lecture.)
-- ============================================================================
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('tp_settle_due_transfers', '1 second', 'select public.tp_settle();');

-- ============================================================================
-- Comptes admin (21) : identifiants et mots de passe hachés en bcrypt
-- ============================================================================

insert into public.admins (id, email, password_hash, label) values
  ('6d54843b-90d3-43f3-9a64-e05e3ee3e7e1', 'admin@t-presta.app', '$2a$06$DQkN6A7mAsIiwJpwfjJr1uCLlqMxYdOn64RF9dHVduaKkOLrlueR2', 'Admin principal'),
  ('1bbd7344-cf69-4b50-893e-db9d58fd6047', 'admin1@t-presta.app', '$2a$06$zHoYo94VKLANmlKNuY7cDeFPMDVGzSOAfR1A83P40fcJH8raMNyjq', 'Admin 01'),
  ('ad9c9051-e6d2-4d41-be01-a4c7ca2c49fc', 'admin2@t-presta.app', '$2a$06$H1M7/4iN9PBtY2/PLu1IZ.i4mP.0yHd5ym4Y5PHHxhuJRM6DB0iBC', 'Admin 02'),
  ('6dc1bbee-2c7a-4c5a-af70-73892414bbe7', 'admin3@t-presta.app', '$2a$06$45OAkWxX0xZYCy/JcpasxuYIOGEGVzrrZVt1iDb8nChsjy2jzEU5e', 'Admin 03'),
  ('ee50d76c-841b-434b-bfc2-641ec83b4229', 'admin4@t-presta.app', '$2a$06$L.gtoPRRzKEoH4I3f//Pbui16oVCKJHpm0CykwU0BXnfUo.Ng821G', 'Admin 04'),
  ('554bc1d3-bf02-45db-9c60-094b5fa4ffc9', 'admin5@t-presta.app', '$2a$06$ZZNz9slaHiLM/Vl7vX08ye3b..LAF46mw1/4ZzI12ciAyiwidefem', 'Admin 05'),
  ('76250c59-e444-4b0e-a8e5-e97cba8a112e', 'admin6@t-presta.app', '$2a$06$q3yL4Fy3t85DqAVd9aq9ceTCfUFzBfSjGfJZNxwVF52o7m301TUqO', 'Admin 06'),
  ('b5a8a6e9-defa-4131-bbab-9f8d8a9cd73b', 'admin7@t-presta.app', '$2a$06$9DD7s9fG7ucnhIXxdZsD6O99ft8FtkoQnYAo5lCcpXkAyV64CRKvG', 'Admin 07'),
  ('b225a3cc-aa95-4021-bf25-17b4088bbcf0', 'admin8@t-presta.app', '$2a$06$m0Qg8yoPr4FotMPvoboJQecIJGHgEsiTC.QcmVeh3Lq/fAz7F3aZe', 'Admin 08'),
  ('9b4c3597-edc4-4420-8c73-f2badc63be29', 'admin9@t-presta.app', '$2a$06$qM5tIqGVzUgP9vAqdBNYM.X87Lq/8dVQvU9pa5GyMLEtL2EdbO1bC', 'Admin 09'),
  ('a5b623d4-ff08-4263-8e65-c96c1ef8d321', 'admin10@t-presta.app', '$2a$06$tjBjAj2G7UGQZdDlbagWRuYxjpZqkIMwA.MVJDDbLV9g1TsJnD.bC', 'Admin 10'),
  ('24c7520d-4c62-4b34-a138-a4ac144116bf', 'admin11@t-presta.app', '$2a$06$k2u12OFwGT6W.EV8ky2Xf.cPCWQVROGWejuneG5pCU1pXHStVQsdC', 'Admin 11'),
  ('f3f7be9f-4043-4994-b177-949402271675', 'admin12@t-presta.app', '$2a$06$/w84NEsWfWf.ixqVLRaY6uxljWouMW7fZyux0ypFTcLp1GePTKW82', 'Admin 12'),
  ('b42ecc41-3409-4950-8748-6e617ff8cf30', 'admin13@t-presta.app', '$2a$06$JwIi9FkpHhdC/xAfDKNto.iD/fAemdY7X.GkRqsB2jvBERQ9.QAs.', 'Admin 13'),
  ('f07816bb-9481-4807-b330-7d53099b909e', 'admin14@t-presta.app', '$2a$06$aX.7TFDaRWtVBs7VTqVK..zsG6OaWlFgewqXbWjFW/mMlSKkcS1h2', 'Admin 14'),
  ('2512b4a4-07aa-43e4-9286-d8782be1812f', 'admin15@t-presta.app', '$2a$06$B4ZebsMMEUbfrcYqPj8f6uRI3UZ0xSGL31.RmndlDqVSdKmJV3DBS', 'Admin 15'),
  ('80c35b89-2686-4e94-a982-95f8e5589812', 'admin16@t-presta.app', '$2a$06$wKex3SmnPFViUN1HpOqFzu8lfYl/KQVdRl3/z7K.uxerzBb.Tku/6', 'Admin 16'),
  ('7d8926b7-f946-4a07-b607-290f4658ff89', 'admin17@t-presta.app', '$2a$06$r8E/wohg/lC.sg3WjAPmGOJouilIZMmJdUK3pGQ93zyX7I3qXk5Xe', 'Admin 17'),
  ('351d6f31-8554-4507-90d9-71800b0e9350', 'admin18@t-presta.app', '$2a$06$9iFI6x1/ZNxEQ9.wwRWgd.Sb32UCR1VYazCPixcSfQQBTEfE.Zkz2', 'Admin 18'),
  ('dfbf950a-1aca-4839-b329-3886edecb5fc', 'admin19@t-presta.app', '$2a$06$ipLvLqj0oXUxELOmjxZlP.ZMY5563VSRLv6vijnP8.VF60dJGa9/S', 'Admin 19'),
  ('2d166a38-313c-4eb7-9248-e0039d89cbfe', 'admin20@t-presta.app', '$2a$06$AgF4p95oWf5mA7rg/fWhp.l2rthPOybeaMiVmHsFCrdvNOGh8B0I6', 'Admin 20')
on conflict (id) do nothing;
