-- SIBC roster: tables, access rules and change history.
-- Run once in Supabase: SQL Editor > New query > paste this whole file > Run.
-- Safe to run again after edits.
--
-- Who can do what
--   Board members (rows in the "board" table): see and change everything.
--   Project leaders: anyone listed on a project's team as "Project Leader" whose
--     email matches their sign-in email. They see only their own project(s),
--     can edit its details and team, and can confirm them. They can't create
--     or delete projects, or see buses, chaperones or other teams.
--   Division directors (rows in "directors"): their division's projects and teams.
--   Advisors (rows in "advisors"): see everything, change nothing.
--   Everyone else, signed in or not: sees nothing.

create table if not exists projects (
  id text primary key,
  season text not null default '',
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists members (
  id text primary key,
  project_id text not null references projects(id) on delete cascade,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists bus (
  id text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
create table if not exists chaperones (
  id text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
-- Board members. Add a row per person in Table Editor (lowercase email).
create table if not exists board (
  email text primary key check (email = lower(email)),
  name text
);
-- Every change to projects, members, bus days and chaperones.
create table if not exists changes (
  id bigserial primary key,
  at timestamptz not null default now(),
  by_email text,
  tbl text not null,
  row_id text not null,
  project_id text,
  action text not null,
  old_data jsonb,
  new_data jsonb
);
create index if not exists changes_project on changes(project_id, at desc);

-- Drop the earlier draft's objects if present.
drop view if exists team_counts;
drop function if exists is_editor();
drop table if exists editors;

create or replace function my_email() returns text
language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function is_board() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from board where email = my_email());
$$;

create or replace function leads(pid text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from members
    where project_id = pid
      and data ->> 'position' = 'Project Leader'
      and lower(data ->> 'email') = my_email()
      and my_email() <> ''
  );
$$;

create or replace function my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'board', is_board(),
    'projects', coalesce((
      select jsonb_agg(distinct project_id) from members
      where data ->> 'position' = 'Project Leader'
        and lower(data ->> 'email') = my_email() and my_email() <> ''
    ), '[]'::jsonb)
  );
$$;

revoke all on function is_board(), leads(text), my_access() from public, anon;
grant execute on function my_email(), is_board(), leads(text), my_access() to authenticated;

alter table projects   enable row level security;
alter table members    enable row level security;
alter table bus        enable row level security;
alter table chaperones enable row level security;
alter table board      enable row level security;
alter table changes    enable row level security;

-- Projects: board does anything; leaders read and update their own.
drop policy if exists projects_board on projects;
create policy projects_board on projects for all to authenticated using (is_board()) with check (is_board());
drop policy if exists projects_leader_read on projects;
create policy projects_leader_read on projects for select to authenticated using (leads(id));
drop policy if exists projects_leader_update on projects;
create policy projects_leader_update on projects for update to authenticated using (leads(id)) with check (leads(id));

-- Team members: board does anything; leaders manage their own project's team.
drop policy if exists members_board on members;
create policy members_board on members for all to authenticated using (is_board()) with check (is_board());
drop policy if exists members_leader on members;
create policy members_leader on members for all to authenticated using (leads(project_id)) with check (leads(project_id));

-- Bus days: board edits; leaders can read (no personal data in them).
drop policy if exists bus_board on bus;
create policy bus_board on bus for all to authenticated using (is_board()) with check (is_board());
drop policy if exists bus_read on bus;
create policy bus_read on bus for select to authenticated
  using (exists (select 1 from members m where m.data ->> 'position' = 'Project Leader' and lower(m.data ->> 'email') = my_email() and my_email() <> ''));

-- Chaperones (900 numbers) and the board list: board only.
drop policy if exists chaperones_board on chaperones;
create policy chaperones_board on chaperones for all to authenticated using (is_board()) with check (is_board());
drop policy if exists board_read on board;
create policy board_read on board for select to authenticated using (is_board());

-- History: board reads all; leaders read their own project's. Nobody edits it.
drop policy if exists changes_read on changes;
create policy changes_read on changes for select to authenticated
  using (is_board() or (project_id is not null and leads(project_id)));

-- Keep updated_at current and record every change.
create or replace function touch() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end; $$;

create or replace function log_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record; pid text;
begin
  if tg_op = 'DELETE' then r := old; else r := new; end if;
  if tg_table_name = 'projects' then pid := r.id;
  elsif tg_table_name = 'members' then pid := r.project_id;
  end if;
  if tg_op = 'UPDATE' and old.data = new.data then return null; end if;
  insert into changes(by_email, tbl, row_id, project_id, action, old_data, new_data)
  values (nullif(my_email(), ''), tg_table_name, r.id, pid, lower(tg_op),
          case when tg_op <> 'INSERT' then old.data end,
          case when tg_op <> 'DELETE' then new.data end);
  return null;
end; $$;

do $$ declare t text; begin
  foreach t in array array['projects','members','bus','chaperones'] loop
    execute format('drop trigger if exists %1$s_touch on %1$s; create trigger %1$s_touch before update on %1$s for each row execute function touch();', t);
    execute format('drop trigger if exists %1$s_log on %1$s; create trigger %1$s_log after insert or update or delete on %1$s for each row execute function log_change();', t);
  end loop;
end $$;

-- Live updates in open browsers (access rules still apply).
do $$ declare t text; begin
  foreach t in array array['projects','members','bus','chaperones'] loop
    begin execute format('alter publication supabase_realtime add table %I', t);
    exception when duplicate_object then null; when undefined_object then null; end;
  end loop;
end $$;

-- =====================================================================
-- v2: division directors and member self-entry. Safe to run on live data:
-- it only adds a table, functions and policies; no existing rows change.
-- =====================================================================

-- Division directors: one row per person per division they run (exact division name).
create table if not exists directors (
  email text not null check (email = lower(email)),
  division text not null,
  name text,
  primary key (email, division)
);
alter table directors enable row level security;
drop policy if exists directors_read on directors;
create policy directors_read on directors for select to authenticated using (is_board() or email = my_email());

create or replace function directs(div text) returns boolean
language sql stable security definer set search_path = public as $$
  select my_email() <> '' and exists (select 1 from directors where email = my_email() and division = div);
$$;

create or replace function directs_project(pid text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from projects p where p.id = pid and directs(p.data ->> 'division'));
$$;

create or replace function my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'board', is_board(),
    'divisions', coalesce((select jsonb_agg(division) from directors where email = my_email() and my_email() <> ''), '[]'::jsonb),
    'projects', coalesce((
      select jsonb_agg(distinct project_id) from members
      where data ->> 'position' = 'Project Leader'
        and lower(data ->> 'email') = my_email() and my_email() <> ''
    ), '[]'::jsonb)
  );
$$;

-- Directors: everything for projects in their division, and those projects' teams.
drop policy if exists projects_director on projects;
create policy projects_director on projects for all to authenticated
  using (directs(data ->> 'division')) with check (directs(data ->> 'division'));
drop policy if exists members_director on members;
create policy members_director on members for all to authenticated
  using (directs_project(project_id)) with check (directs_project(project_id));

drop policy if exists bus_read on bus;
create policy bus_read on bus for select to authenticated
  using (exists (select 1 from directors d where d.email = my_email())
      or exists (select 1 from members m where m.data ->> 'position' = 'Project Leader' and lower(m.data ->> 'email') = my_email() and my_email() <> ''));

drop policy if exists changes_read on changes;
create policy changes_read on changes for select to authenticated
  using (is_board() or (project_id is not null and (leads(project_id) or directs_project(project_id))));

-- Member self-entry through a project's sign-up link (#join-<project>-<code>).
-- The code lives in the project's data (joinCode); only people who manage the
-- project can see it. These functions check it, and a member can only ever
-- write or read their own entry, under the email they signed in with.
create or replace function join_info(pid text, code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('name', data ->> 'name', 'season', data ->> 'season', 'division', data ->> 'division')
  from projects
  where id = pid and coalesce(data ->> 'joinCode', '') <> '' and data ->> 'joinCode' = code and my_email() <> '';
$$;

create or replace function my_entry(pid text, code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select m.data from members m join projects p on p.id = m.project_id
  where m.project_id = pid and coalesce(p.data ->> 'joinCode', '') <> '' and p.data ->> 'joinCode' = code
    and my_email() <> '' and lower(m.data ->> 'email') = my_email()
  limit 1;
$$;

create or replace function join_project(pid text, code text, details jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare e text := my_email(); cur members%rowtype; clean jsonb; mid text;
begin
  if e = '' then raise exception 'Sign in first'; end if;
  if join_info(pid, code) is null then raise exception 'This sign-up link is not valid'; end if;
  clean := jsonb_build_object(
    'first',  left(coalesce(details ->> 'first', ''), 80),
    'last',   left(coalesce(details ->> 'last', ''), 80),
    'nd900',  left(regexp_replace(coalesce(details ->> 'nd900', ''), '\D', '', 'g'), 12),
    'cell',   left(coalesce(details ->> 'cell', ''), 30),
    'dob',    case when coalesce(details ->> 'dob', '') ~ '^\d{4}-\d{2}-\d{2}$' then details ->> 'dob' else '' end,
    'notes',  left(coalesce(details ->> 'notes', ''), 300));
  select * into cur from members where project_id = pid and lower(data ->> 'email') = e limit 1;
  if found then
    update members set data = data || clean || jsonb_build_object('selfEntered', true) where id = cur.id;
    mid := cur.id;
  else
    mid := 'm' || substr(md5(random()::text || clock_timestamp()::text), 1, 12);
    insert into members(id, project_id, data) values (mid, pid,
      clean || jsonb_build_object('id', mid, 'projectId', pid, 'email', e, 'position', 'Travel Team', 'selfEntered', true));
  end if;
  return (select data from members where id = mid);
end; $$;

revoke all on function directs(text), directs_project(text), join_info(text, text), my_entry(text, text), join_project(text, text, jsonb) from public, anon;
grant execute on function directs(text), directs_project(text), join_info(text, text), my_entry(text, text), join_project(text, text, jsonb), my_access() to authenticated;

-- =====================================================================
-- v3: season settings, project leader sign-up, and officer-only fields.
-- Safe to run on live data, and safe to run twice: it only adds tables,
-- functions, policies and one trigger. No existing rows change.
-- =====================================================================

-- Settings, one row each. 'due-<season>': due dates and the Monica form link.
-- 'signup': the project leader sign-up code. 'chaperones': who is in the pool.
create table if not exists settings (
  id text primary key,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
alter table settings enable row level security;
drop policy if exists settings_board on settings;
create policy settings_board on settings for all to authenticated using (is_board()) with check (is_board());
drop policy if exists settings_director_read on settings;
create policy settings_director_read on settings for select to authenticated
  using ((id = 'signup' or id like 'due-%') and exists (select 1 from directors d where d.email = my_email()));
drop policy if exists settings_leader_read on settings;
create policy settings_leader_read on settings for select to authenticated
  using (id like 'due-%' and jsonb_array_length(my_access() -> 'projects') > 0);

-- Advisors: one row per person (lowercase email). They sign in and see what the exec
-- board sees, and can change nothing. Being on the chaperone list gives no access.
create table if not exists advisors (
  email text primary key check (email = lower(email)),
  name text
);
alter table advisors enable row level security;

create or replace function is_advisor() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from advisors where email = my_email());
$$;
revoke all on function is_advisor() from public, anon;
grant execute on function is_advisor() to authenticated;

do $$ declare t text; begin
  foreach t in array array['projects','members','bus','chaperones','board','directors','changes','settings','advisors'] loop
    execute format('drop policy if exists %1$s_advisor_read on %1$s; create policy %1$s_advisor_read on %1$s for select to authenticated using (is_advisor());', t);
  end loop;
end $$;
drop policy if exists advisors_board_read on advisors;
create policy advisors_board_read on advisors for select to authenticated using (is_board());

create or replace function my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'board', is_board(),
    'advisor', is_advisor(),
    'divisions', coalesce((select jsonb_agg(division) from directors where email = my_email() and my_email() <> ''), '[]'::jsonb),
    'projects', coalesce((
      select jsonb_agg(distinct project_id) from members
      where data ->> 'position' = 'Project Leader'
        and lower(data ->> 'email') = my_email() and my_email() <> ''
    ), '[]'::jsonb)
  );
$$;

-- People who used the project leader sign-up form and are waiting for approval.
-- Nobody writes here directly: request_lead() adds rows, approve_leader() uses them up.
create table if not exists leader_requests (
  id text primary key,
  project_id text not null references projects(id) on delete cascade,
  email text not null,
  data jsonb not null,
  updated_at timestamptz not null default now()
);
alter table leader_requests enable row level security;
drop policy if exists leader_requests_read on leader_requests;
create policy leader_requests_read on leader_requests for select to authenticated using (is_board() or directs_project(project_id));
drop policy if exists leader_requests_delete on leader_requests;
create policy leader_requests_delete on leader_requests for delete to authenticated using (is_board() or directs_project(project_id));

-- The season's projects, for someone holding the current sign-up code.
create or replace function lead_info(code text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'season', s.data ->> 'season',
    'projects', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.data ->> 'name', 'division', p.data ->> 'division') order by p.data ->> 'name')
                          from projects p where p.season = s.data ->> 'season'), '[]'::jsonb),
    'mine', (select r.data from leader_requests r where r.email = my_email() and r.data ->> 'season' = s.data ->> 'season' limit 1))
  from settings s
  where s.id = 'signup' and coalesce(s.data ->> 'code', '') <> '' and s.data ->> 'code' = lead_info.code and my_email() <> '';
$$;

create or replace function clean_details(details jsonb) returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'first',  left(coalesce(details ->> 'first', ''), 80),
    'last',   left(coalesce(details ->> 'last', ''), 80),
    'nd900',  left(regexp_replace(coalesce(details ->> 'nd900', ''), '\D', '', 'g'), 12),
    'cell',   left(coalesce(details ->> 'cell', ''), 30),
    'dob',    case when coalesce(details ->> 'dob', '') ~ '^\d{4}-\d{2}-\d{2}$' then details ->> 'dob' else '' end);
$$;

create or replace function request_lead(code text, pid text, details jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare e text := my_email(); s text; rid text; d jsonb;
begin
  if e = '' then raise exception 'Sign in first'; end if;
  s := lead_info(code) ->> 'season';
  if s is null then raise exception 'Leader sign-up is closed'; end if;
  if not exists (select 1 from projects where id = pid and season = s) then raise exception 'Pick a project'; end if;
  if leads(pid) then raise exception 'You are already a leader of this project'; end if;
  rid := 'r' || md5(e || '|' || s); -- one request per person per season; sending again replaces it
  d := clean_details(details) || jsonb_build_object('id', rid, 'projectId', pid, 'email', e, 'season', s);
  insert into leader_requests(id, project_id, email, data) values (rid, pid, e, d)
    on conflict (id) do update set project_id = excluded.project_id, data = excluded.data, updated_at = now();
  return d;
end; $$;

-- Puts an approved person on the team as Project Leader, which is what gives them access.
create or replace function approve_leader(rid text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare r leader_requests%rowtype; mid text; d jsonb;
begin
  select * into r from leader_requests where id = rid for update;
  if not found then raise exception 'Someone already handled this request'; end if;
  if not (is_board() or directs_project(r.project_id)) then raise exception 'You don''t have access to approve this'; end if;
  d := clean_details(r.data) || jsonb_build_object('email', r.email, 'position', 'Project Leader', 'selfEntered', true);
  select id into mid from members where project_id = r.project_id and lower(data ->> 'email') = r.email limit 1;
  if mid is not null then
    update members set data = data || d where id = mid;
  else
    mid := 'm' || substr(md5(random()::text || clock_timestamp()::text), 1, 12);
    insert into members(id, project_id, data) values (mid, r.project_id,
      d || jsonb_build_object('id', mid, 'projectId', r.project_id, 'notes', ''));
  end if;
  delete from leader_requests where id = rid;
  return (select data from members where id = mid);
end; $$;

revoke all on function lead_info(text), request_lead(text, text, jsonb), approve_leader(text) from public, anon;
grant execute on function lead_info(text), request_lead(text, text, jsonb), approve_leader(text), clean_details(jsonb) to authenticated;

-- Saves only the fields someone changed, so two people working on the same project at the
-- same moment don't overwrite each other. Runs with the caller's own access rules.
create or replace function merge_json(a jsonb, b jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select case when jsonb_typeof(a) = 'object' and jsonb_typeof(b) = 'object' then
    a || coalesce((select jsonb_object_agg(e.key, case when a ? e.key then merge_json(a -> e.key, e.value) else e.value end) from jsonb_each(b) e), '{}'::jsonb)
  else b end;
$$;

create or replace function save_fields(tbl text, rid text, patch jsonb) returns jsonb
language plpgsql volatile security invoker set search_path = public as $$
declare d jsonb;
begin
  if tbl = 'projects' then
    update projects set data = merge_json(data, patch), season = coalesce(patch ->> 'season', season) where id = rid returning data into d;
  elsif tbl in ('members', 'bus', 'chaperones', 'settings') then
    execute format('update %I set data = merge_json(data, $1) where id = $2 returning data', tbl) using patch, rid into d;
  else raise exception 'Unknown table';
  end if;
  return d;
end; $$;
revoke all on function save_fields(text, text, jsonb), merge_json(jsonb, jsonb) from public, anon;
grant execute on function save_fields(text, text, jsonb), merge_json(jsonb, jsonb) to authenticated;

-- ND Central and dues belong to the officers. When a project leader saves their project,
-- those fields, the division and the season keep the values they already had.
create or replace function guard_project() returns trigger language plpgsql as $$
declare k text; st jsonb;
begin
  if my_email() = '' or is_board() or directs(old.data ->> 'division') then return new; end if;
  st := case when jsonb_typeof(new.data -> 'status') = 'object' then new.data -> 'status' else '{}'::jsonb end;
  foreach k in array array['ndCentral','ndCentralLink','ndRoster','generalDues','travelDues','duesRoster'] loop
    if old.data -> 'status' ? k then st := st || jsonb_build_object(k, old.data -> 'status' -> k); else st := st - k; end if;
  end loop;
  new.data := new.data || jsonb_build_object('status', st, 'division', old.data -> 'division', 'season', old.data -> 'season');
  new.season := old.season;
  return new;
end; $$;
drop trigger if exists projects_guard on projects;
create trigger projects_guard before update on projects for each row execute function guard_project();

do $$ declare t text; begin
  foreach t in array array['settings','leader_requests'] loop
    execute format('drop trigger if exists %1$s_touch on %1$s; create trigger %1$s_touch before update on %1$s for each row execute function touch();', t);
    begin execute format('alter publication supabase_realtime add table %I', t);
    exception when duplicate_object then null; when undefined_object then null; end;
  end loop;
end $$;
