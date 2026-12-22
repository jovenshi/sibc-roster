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
