-- ============================================================================
-- Integraly Ops — esquema de base de datos para Supabase (Postgres)
-- Ejecuta esto entero en el SQL Editor de tu proyecto Supabase (una sola vez).
-- ============================================================================

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Tabla: profiles (una fila por persona con acceso a la herramienta)
-- ---------------------------------------------------------------------------
create table if not exists profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null default 'developer' check (role in ('admin', 'director', 'developer', 'comercial')),
  full_name text,
  -- color del avatar (#RRGGBB); vacío = automático
  color text constraint profiles_color_hex check (color is null or color ~ '^#[0-9A-Fa-f]{6}$'),
  -- avisos por email (Ajustes)
  notify_task_assigned boolean not null default true,
  notify_task_comments boolean not null default true,
  created_at timestamptz not null default now(),
  added_by uuid references auth.users (id)
);

-- ---------------------------------------------------------------------------
-- Tabla: clients
-- ---------------------------------------------------------------------------
create table if not exists clients (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  -- contact_name / email / phone: sin uso desde que hay varios contactos (contacts)
  contact_name text default '',
  email text default '',
  phone text default '',
  -- [{ name, role, email, phone }]
  contacts jsonb not null default '[]'::jsonb,
  status text not null default 'lead' check (status in ('lead', 'prospect', 'client', 'former')),
  notes text default '',
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Tabla: projects
-- ---------------------------------------------------------------------------
create table if not exists projects (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  client_id uuid references clients (id) on delete set null,
  -- 'cliente' (por defecto) o 'laboratorio' (producto propio, sin cliente)
  kind text not null default 'cliente' constraint projects_kind_check check (kind in ('cliente', 'laboratorio')),
  -- cada tipo tiene sus estados (ver projects_status_check más abajo)
  status text not null default 'descubrimiento',
  owner_id uuid references auth.users (id),
  developer_ids uuid[] not null default '{}',
  next_step text default '',
  description text default '',
  notes_doc text default '',
  notes_updated_at timestamptz,
  notes_updated_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create index if not exists projects_developer_ids_idx on projects using gin (developer_ids);

-- ---------------------------------------------------------------------------
-- Tabla: tasks
-- ---------------------------------------------------------------------------
create table if not exists tasks (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  title text not null,
  assignee_id uuid references auth.users (id),
  assigned_to_client boolean not null default false,
  done boolean not null default false,
  done_at timestamptz,
  -- columna "En curso" del tablero ("Hecha" es done)
  in_progress boolean not null default false,
  due_date date,
  description text not null default '',
  -- fase: backlog → next → doing → testing → deploy → production (= done)
  stage text not null default 'backlog' check (stage in ('backlog', 'next', 'doing', 'testing', 'deploy', 'production')),
  -- orden manual (arrastrar): menor = más arriba
  position double precision not null default -extract(epoch from now()),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
create index if not exists tasks_project_id_idx on tasks (project_id);

-- ---------------------------------------------------------------------------
-- Tabla: files (metadatos; el binario vive en Supabase Storage)
-- ---------------------------------------------------------------------------
create table if not exists files (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  storage_path text not null,
  filename text not null,
  content_type text,
  size_bytes bigint,
  uploaded_by uuid references auth.users (id),
  uploaded_at timestamptz not null default now()
);
create index if not exists files_project_id_idx on files (project_id);
alter table files add column if not exists task_id uuid references tasks (id) on delete set null;
create index if not exists files_task_id_idx on files (task_id);

-- ---------------------------------------------------------------------------
-- Tabla: notes (comentarios/actividad por proyecto)
-- ---------------------------------------------------------------------------
create table if not exists notes (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  author_id uuid references auth.users (id),
  text text not null,
  image_paths text[] not null default '{}',
  created_at timestamptz not null default now(),
  edited_at timestamptz
);
create index if not exists notes_project_id_idx on notes (project_id);

-- ---------------------------------------------------------------------------
-- Funciones auxiliares (SECURITY DEFINER: evitan recursión de RLS)
-- ---------------------------------------------------------------------------
create or replace function is_admin()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from profiles where id = auth.uid() and role = 'admin'
  );
$$;

-- Admin o director de proyecto: acceso completo a los datos (no al equipo)
create or replace function is_staff()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from profiles where id = auth.uid() and role in ('admin', 'director')
  );
$$;

-- Equipo de proyectos: todos menos el rol comercial
create or replace function is_team()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from profiles where id = auth.uid() and role in ('admin', 'director', 'developer')
  );
$$;

-- Acceso a la sección Comercial: admin y comercial
create or replace function has_sales_access()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from profiles where id = auth.uid() and role in ('admin', 'comercial')
  );
$$;

create or replace function is_project_member(pid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select is_team() and exists (
    select 1 from projects p
    where p.id = pid
      and (is_staff() or p.owner_id = auth.uid() or auth.uid() = any(p.developer_ids))
  );
$$;

-- Actualiza SOLO el "próximo paso" de un proyecto; permitido a cualquier
-- miembro del proyecto (no hace falta ser admin para esto).
create or replace function update_next_step(pid uuid, val text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not is_project_member(pid) then
    raise exception 'No tienes acceso a este proyecto';
  end if;
  update projects set next_step = val, updated_at = now() where id = pid;
end;
$$;

grant execute on function is_admin() to authenticated;
grant execute on function is_staff() to authenticated;
grant execute on function is_team() to authenticated;
grant execute on function has_sales_access() to authenticated;
grant execute on function is_project_member(uuid) to authenticated;
grant execute on function update_next_step(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Salvaguardas sobre cambios de rol (evita que alguien se auto-promocione
-- a admin, y evita quedarse sin ningún admin)
-- ---------------------------------------------------------------------------
create or replace function validate_role_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role then
    if not is_admin() then
      raise exception 'Solo un administrador puede cambiar roles';
    end if;
    if old.role = 'admin' and new.role <> 'admin'
       and (select count(*) from profiles where role = 'admin') <= 1 then
      raise exception 'No puedes quitar al único administrador';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_role_change on profiles;
create trigger trg_validate_role_change
  before update on profiles
  for each row execute function validate_role_change();

create or replace function protect_last_admin_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.role = 'admin' and (select count(*) from profiles where role = 'admin') <= 1 then
    raise exception 'No puedes quitar al único administrador';
  end if;
  return old;
end;
$$;

drop trigger if exists trg_protect_last_admin_delete on profiles;
create trigger trg_protect_last_admin_delete
  before delete on profiles
  for each row execute function protect_last_admin_delete();

-- Red de seguridad: si alguna vez un usuario autenticado no tiene fila en
-- profiles todavía (por ejemplo, invitado fuera de la app), se le crea una
-- con rol "developer" al iniciar sesión por primera vez.
create or replace function handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into profiles (id, role) values (new.id, 'developer')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists trg_handle_new_auth_user on auth.users;
create trigger trg_handle_new_auth_user
  after insert on auth.users
  for each row execute function handle_new_auth_user();

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table profiles enable row level security;
alter table clients enable row level security;
alter table projects enable row level security;
alter table tasks enable row level security;
alter table files enable row level security;
alter table notes enable row level security;

-- profiles
create policy "profiles_select" on profiles for select to authenticated using (true);
create policy "profiles_insert_admin" on profiles for insert to authenticated with check (is_admin());
create policy "profiles_update_admin" on profiles for update to authenticated using (is_admin()) with check (is_admin());
create policy "profiles_update_self_name" on profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy "profiles_delete_admin" on profiles for delete to authenticated using (is_admin());

-- clients — visibles para todo el equipo; solo admins escriben
create policy "clients_select" on clients for select to authenticated using (is_team());
create policy "clients_write_admin" on clients for insert to authenticated with check (is_staff());
create policy "clients_update_admin" on clients for update to authenticated using (is_staff()) with check (is_staff());
create policy "clients_delete_admin" on clients for delete to authenticated using (is_staff());

-- projects — solo ven/editan quienes son miembros (o admins); crear/editar
-- metadatos completos es solo de admins (el "próximo paso" se actualiza
-- aparte vía la función update_next_step, abierta a cualquier miembro).
create policy "projects_select_member" on projects for select to authenticated
  using (is_team() and (is_staff() or owner_id = auth.uid() or auth.uid() = any(developer_ids)));
create policy "projects_insert_admin" on projects for insert to authenticated with check (is_staff());
create policy "projects_update_admin" on projects for update to authenticated using (is_staff()) with check (is_staff());
create policy "projects_delete_admin" on projects for delete to authenticated using (is_staff());

-- tasks
create policy "tasks_select_member" on tasks for select to authenticated using (is_project_member(project_id));
create policy "tasks_insert_member" on tasks for insert to authenticated with check (is_project_member(project_id));
create policy "tasks_update_member" on tasks for update to authenticated
  using (is_project_member(project_id) and (is_staff() or assignee_id = auth.uid() or created_by = auth.uid()))
  with check (is_project_member(project_id));
create policy "tasks_delete_owner" on tasks for delete to authenticated
  using (is_staff() or created_by = auth.uid());

-- files
create policy "files_select_member" on files for select to authenticated using (is_project_member(project_id));
create policy "files_insert_member" on files for insert to authenticated with check (is_project_member(project_id));
create policy "files_delete_owner" on files for delete to authenticated
  using (is_staff() or uploaded_by = auth.uid());

-- notes
create policy "notes_select_member" on notes for select to authenticated using (is_project_member(project_id));
create policy "notes_insert_member" on notes for insert to authenticated with check (is_project_member(project_id));
create policy "notes_update_author" on notes for update to authenticated
  using (author_id = auth.uid() or is_staff())
  with check ((author_id = auth.uid() or is_staff()) and is_project_member(project_id));
create policy "notes_delete_owner" on notes for delete to authenticated
  using (is_staff());

-- ---------------------------------------------------------------------------
-- Realtime: para que la app se actualice en vivo entre pestañas/personas
-- ---------------------------------------------------------------------------
alter publication supabase_realtime add table projects, tasks, files, notes, profiles, clients;

-- ---------------------------------------------------------------------------
-- Storage: bucket privado para archivos de proyecto
-- Ruta esperada de cada objeto: "<project_id>/<nombre-de-archivo>"
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('project-files', 'project-files', false)
on conflict (id) do nothing;

create policy "project_files_select" on storage.objects for select to authenticated
  using (bucket_id = 'project-files' and is_project_member(((storage.foldername(name))[1])::uuid));
create policy "project_files_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'project-files' and is_project_member(((storage.foldername(name))[1])::uuid));
create policy "project_files_delete" on storage.objects for delete to authenticated
  using (bucket_id = 'project-files' and (is_staff() or owner = auth.uid()));

-- ---------------------------------------------------------------------------
-- Registro de actividad (ver migrations/2026-09-29_registro_actividad.sql)
-- ---------------------------------------------------------------------------

create table if not exists activity (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  actor_id uuid references auth.users (id) on delete set null,
  kind text not null,
  data jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists activity_project_id_idx on activity (project_id);
create index if not exists activity_created_at_idx on activity (created_at desc);

alter table activity enable row level security;
drop policy if exists "activity_select_member" on activity;
create policy "activity_select_member" on activity for select to authenticated
  using (is_project_member(project_id));

-- Helper para insertar una entrada
create or replace function log_activity(pid uuid, k text, d jsonb)
returns void
language sql
security definer
set search_path = public
as $$
  insert into activity (project_id, actor_id, kind, data) values (pid, auth.uid(), k, coalesce(d, '{}'));
$$;
revoke execute on function log_activity(uuid, text, jsonb) from public, authenticated, anon;

-- ---------------------------------------------------------------------------
-- projects
-- ---------------------------------------------------------------------------
create or replace function trg_activity_projects()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  dev uuid;
begin
  if tg_op = 'INSERT' then
    perform log_activity(new.id, 'project_created', jsonb_build_object('status', new.status));
    return new;
  end if;

  if new.status is distinct from old.status then
    perform log_activity(new.id, 'status_changed', jsonb_build_object('from', old.status, 'to', new.status));
  end if;
  if new.owner_id is distinct from old.owner_id then
    perform log_activity(new.id, 'owner_changed', jsonb_build_object('from', old.owner_id, 'to', new.owner_id));
  end if;
  if new.developer_ids is distinct from old.developer_ids then
    foreach dev in array coalesce(new.developer_ids, '{}') loop
      if not (dev = any(coalesce(old.developer_ids, '{}'))) then
        perform log_activity(new.id, 'developer_added', jsonb_build_object('user_id', dev));
      end if;
    end loop;
  end if;
  if new.notes_doc is distinct from old.notes_doc then
    perform log_activity(new.id, 'notes_edited', '{}');
  end if;
  if coalesce(new.next_step, '') <> '' and new.next_step is distinct from old.next_step then
    perform log_activity(new.id, 'next_step', jsonb_build_object('text', left(new.next_step, 200)));
  end if;
  return new;
end;
$$;

drop trigger if exists trg_activity_projects on projects;
create trigger trg_activity_projects
  after insert or update on projects
  for each row execute function trg_activity_projects();

-- ---------------------------------------------------------------------------
-- tasks
-- ---------------------------------------------------------------------------
create or replace function trg_activity_tasks()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform log_activity(new.project_id, 'task_created', jsonb_build_object(
      'title', left(new.title, 200),
      'assignee_id', new.assignee_id,
      'client', new.assigned_to_client));
  elsif new.done and not old.done then
    perform log_activity(new.project_id, 'task_done', jsonb_build_object(
      'title', left(new.title, 200),
      'client', new.assigned_to_client));
  end if;
  return new;
end;
$$;

drop trigger if exists trg_activity_tasks on tasks;
create trigger trg_activity_tasks
  after insert or update on tasks
  for each row execute function trg_activity_tasks();

-- ---------------------------------------------------------------------------
-- files
-- ---------------------------------------------------------------------------
create or replace function trg_activity_files()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform log_activity(new.project_id, 'file_uploaded', jsonb_build_object('filename', new.filename));
  return new;
end;
$$;

drop trigger if exists trg_activity_files on files;
create trigger trg_activity_files
  after insert on files
  for each row execute function trg_activity_files();

-- ---------------------------------------------------------------------------
-- notes (actualizaciones)
-- ---------------------------------------------------------------------------
create or replace function trg_activity_notes()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform log_activity(new.project_id, 'update_posted', jsonb_build_object(
    'text', left(new.text, 280),
    'images', coalesce(array_length(new.image_paths, 1), 0)));
  return new;
end;
$$;

drop trigger if exists trg_activity_notes on notes;
create trigger trg_activity_notes
  after insert on notes
  for each row execute function trg_activity_notes();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'activity'
  ) then
    alter publication supabase_realtime add table activity;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Scope de cada proyecto (ver migrations/2026-09-30_scope.sql)
-- ---------------------------------------------------------------------------
create table if not exists scope_items (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  title text not null,
  description text not null default '',
  status text not null default 'incluido' check (status in ('incluido', 'excluido', 'por_decidir')),
  block text not null default '',
  is_extension boolean not null default false,
  position integer not null default 0,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null
);
create index if not exists scope_items_project_id_idx on scope_items (project_id);

alter table scope_items enable row level security;
drop policy if exists "scope_select_member" on scope_items;
drop policy if exists "scope_insert_staff" on scope_items;
drop policy if exists "scope_update_staff" on scope_items;
drop policy if exists "scope_delete_staff" on scope_items;
create policy "scope_select_member" on scope_items for select to authenticated using (is_project_member(project_id));
create policy "scope_insert_staff" on scope_items for insert to authenticated with check (is_staff());
create policy "scope_update_staff" on scope_items for update to authenticated using (is_staff()) with check (is_staff());
create policy "scope_delete_staff" on scope_items for delete to authenticated using (is_staff());

alter table projects add column if not exists scope_closed_at timestamptz;
alter table projects add column if not exists scope_closed_by uuid references auth.users (id) on delete set null;
alter table projects add column if not exists scope_source_file_id uuid references files (id) on delete set null;

-- Realtime: que los cambios del scope se vean en vivo
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'scope_items'
  ) then
    alter publication supabase_realtime add table scope_items;
  end if;
end;
$$;

-- ============================================================================
-- Después de ejecutar este script, crea a la primera persona administradora
-- a mano (ver README.md, sección "Primer arranque").
-- ============================================================================

-- ===========================================================================
-- Sección Comercial (ver migrations/2026-10-08_comercial.sql)
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 3) Empresas del embudo
-- ---------------------------------------------------------------------------
create table if not exists prospects (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  zone text check (zone in ('rodalies', 'alejados')),
  -- calle y número (la población va en city)
  address text not null default '',
  city text not null default '',
  province text not null default '',
  phone text not null default '',
  mobile text not null default '',
  email text not null default '',
  -- código en el sistema de Ana (App Informàtica Gavà)
  app_code text,
  source text not null default 'propio' constraint prospects_source_check
    check (source in ('ana', 'silleda', 'pipeline', 'propio', 'prospeccion')),
  -- privada: solo la ven admin (prospección de Eloi); ver 2026-10-20_prospeccion_privada.sql
  is_private boolean not null default false,
  sector text not null default '',
  website text not null default '',
  employees text not null default '',
  -- prioridad: 'A' llamar primero · 'B' después · 'C' poco encaje · null sin prioridad
  priority text constraint prospects_priority_check check (priority is null or priority in ('A', 'B', 'C')),
  status text not null default 'sin_contactar'
    check (status in ('sin_contactar', 'contactada', 'reunion_hecha', 'propuesta_enviada', 'cerrada', 'descartada')),
  owner_id uuid references profiles (id) on delete set null,
  next_action text not null default '',
  next_action_date date,
  -- al cerrarse: cliente y proyecto creados en el OPS a partir de esta empresa
  client_id uuid references clients (id) on delete set null,
  project_id uuid references projects (id) on delete set null,
  created_by uuid references auth.users (id) default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- último movimiento (cambio o nota): para ver lo que lleva días sin tocar
  last_touched_at timestamptz not null default now()
);
create index if not exists prospects_status_idx on prospects (status);
create index if not exists prospects_last_touched_idx on prospects (last_touched_at);
create unique index if not exists prospects_app_code_uniq on prospects (app_code) where app_code is not null and app_code <> '';

create table if not exists prospect_events (
  id uuid primary key default gen_random_uuid(),
  prospect_id uuid not null references prospects (id) on delete cascade,
  actor_id uuid references auth.users (id) on delete set null default auth.uid(),
  -- note: escrita a mano · created / status / owner / next_action: automáticas
  kind text not null check (kind in ('note', 'created', 'status', 'owner', 'next_action')),
  text text not null default '',
  data jsonb not null default '{}',
  created_at timestamptz not null default now(),
  edited_at timestamptz
);
create index if not exists prospect_events_prospect_idx on prospect_events (prospect_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 4) Historial automático y "último movimiento"
-- ---------------------------------------------------------------------------
-- last_touched_at: solo lo comercial (estado, responsable, próxima acción; las notas lo
-- actualizan aparte). Corregir datos de contacto no cuenta como movimiento.
create or replace function trg_prospects_before_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Enlazar con cliente/proyecto es cosa de admin/director (crean el proyecto)
  if (new.client_id is distinct from old.client_id or new.project_id is distinct from old.project_id)
     and not is_staff() then
    raise exception 'Solo admin puede enlazar la empresa con un cliente o proyecto';
  end if;
  new.updated_at := now();
  -- Movimiento comercial: estado, responsable o próxima acción
  if new.status is distinct from old.status
     or new.owner_id is distinct from old.owner_id
     or new.next_action is distinct from old.next_action
     or new.next_action_date is distinct from old.next_action_date then
    new.last_touched_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prospects_before_update on prospects;
create trigger trg_prospects_before_update
  before update on prospects
  for each row execute function trg_prospects_before_update();

create or replace function trg_prospects_log()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    insert into prospect_events (prospect_id, actor_id, kind, data)
    values (new.id, auth.uid(), 'created', jsonb_build_object('source', new.source));
    return new;
  end if;

  if new.status is distinct from old.status then
    insert into prospect_events (prospect_id, actor_id, kind, data)
    values (new.id, auth.uid(), 'status', jsonb_build_object('from', old.status, 'to', new.status));
  end if;
  if new.owner_id is distinct from old.owner_id then
    insert into prospect_events (prospect_id, actor_id, kind, data)
    values (new.id, auth.uid(), 'owner', jsonb_build_object('from', old.owner_id, 'to', new.owner_id));
  end if;
  if new.next_action is distinct from old.next_action or new.next_action_date is distinct from old.next_action_date then
    insert into prospect_events (prospect_id, actor_id, kind, text, data)
    values (new.id, auth.uid(), 'next_action', new.next_action, jsonb_build_object('date', new.next_action_date));
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prospects_log on prospects;
create trigger trg_prospects_log
  after insert or update on prospects
  for each row execute function trg_prospects_log();

-- Una nota nueva también cuenta como movimiento
create or replace function trg_prospect_note_touch()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.kind = 'note' then
    update prospects set last_touched_at = now() where id = new.prospect_id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prospect_note_touch on prospect_events;
create trigger trg_prospect_note_touch
  after insert on prospect_events
  for each row execute function trg_prospect_note_touch();

-- Las funciones de los triggers no se llaman a mano
revoke execute on function trg_prospects_before_update() from public, authenticated, anon;
revoke execute on function trg_prospects_log() from public, authenticated, anon;
revoke execute on function trg_prospect_note_touch() from public, authenticated, anon;

-- ---------------------------------------------------------------------------
-- 5) Permisos (RLS): solo admin y comercial
-- ---------------------------------------------------------------------------
alter table prospects enable row level security;
alter table prospect_events enable row level security;

drop policy if exists "prospects_select_sales" on prospects;
drop policy if exists "prospects_insert_sales" on prospects;
drop policy if exists "prospects_update_sales" on prospects;
drop policy if exists "prospects_delete_admin" on prospects;
create policy "prospects_select_sales" on prospects for select to authenticated using (has_sales_access());
create policy "prospects_insert_sales" on prospects for insert to authenticated with check (has_sales_access());
create policy "prospects_update_sales" on prospects for update to authenticated
  using (has_sales_access()) with check (has_sales_access());
create policy "prospects_delete_admin" on prospects for delete to authenticated using (is_admin());

-- Historial: se lee entero; a mano solo se escriben notas propias (lo demás
-- lo apuntan los triggers); cada uno edita/borra sus notas, admin cualquiera.
drop policy if exists "prospect_events_select_sales" on prospect_events;
drop policy if exists "prospect_events_insert_note" on prospect_events;
drop policy if exists "prospect_events_update_note" on prospect_events;
drop policy if exists "prospect_events_delete_note" on prospect_events;
create policy "prospect_events_select_sales" on prospect_events for select to authenticated
  using (has_sales_access());
create policy "prospect_events_insert_note" on prospect_events for insert to authenticated
  with check (has_sales_access() and kind = 'note' and actor_id = auth.uid());
create policy "prospect_events_update_note" on prospect_events for update to authenticated
  using (has_sales_access() and kind = 'note' and (actor_id = auth.uid() or is_admin()))
  with check (has_sales_access() and kind = 'note' and (actor_id = auth.uid() or is_admin()));
create policy "prospect_events_delete_note" on prospect_events for delete to authenticated
  using (has_sales_access() and kind = 'note' and (actor_id = auth.uid() or is_admin()));

-- ---------------------------------------------------------------------------
-- 6) Realtime (respeta RLS: cada uno solo recibe lo que puede ver)
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'prospects') then
    alter publication supabase_realtime add table prospects;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'prospect_events') then
    alter publication supabase_realtime add table prospect_events;
  end if;
end $$;

-- ===========================================================================
-- Enlaces importantes de cada proyecto (ver migrations/2026-10-09_enlaces_proyecto.sql)
-- Solo enlaces, nunca credenciales.
-- ===========================================================================

create table if not exists project_links (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  label text not null check (length(trim(label)) > 0),
  url text not null,
  category text not null check (category in ('produccion', 'infraestructura', 'repositorio', 'documentos', 'cliente')),
  featured boolean not null default false,
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint project_links_url_http check (url ~* '^https?://\S+$'),
  -- nada de https://usuario:contraseña@…
  constraint project_links_no_userinfo check (url !~* '^[a-z]+://[^/?#]*@'),
  -- nada de claves, tokens ni firmas en la URL
  constraint project_links_no_secrets check (
    url !~* '[?&#](token|access_token|refresh_token|id_token|key|api_key|apikey|api-key|secret|client_secret|password|passwd|pwd|pass|auth|sig|signature|x-amz-signature|x-amz-credential|x-goog-signature|x-goog-credential)='
  )
);
create index if not exists project_links_project_idx on project_links (project_id);
-- Como mucho un enlace destacado por proyecto
create unique index if not exists project_links_one_featured on project_links (project_id) where featured;

create or replace function trg_project_links_touch()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_project_links_touch on project_links;
create trigger trg_project_links_touch
  before update on project_links
  for each row execute function trg_project_links_touch();

-- Actividad: "ha añadido el enlace X" (sin la URL)
create or replace function trg_activity_links()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform log_activity(new.project_id, 'link_added', jsonb_build_object('label', new.label, 'category', new.category));
  return new;
end;
$$;
revoke execute on function trg_activity_links() from public, authenticated, anon;

drop trigger if exists trg_activity_links on project_links;
create trigger trg_activity_links
  after insert on project_links
  for each row execute function trg_activity_links();

-- Permisos
alter table project_links enable row level security;
drop policy if exists "links_select_member" on project_links;
drop policy if exists "links_insert_member" on project_links;
drop policy if exists "links_update_member" on project_links;
drop policy if exists "links_delete_owner" on project_links;
create policy "links_select_member" on project_links for select to authenticated
  using (is_project_member(project_id));
create policy "links_insert_member" on project_links for insert to authenticated
  with check (is_project_member(project_id) and created_by = auth.uid());
create policy "links_update_member" on project_links for update to authenticated
  using (is_project_member(project_id)) with check (is_project_member(project_id));
create policy "links_delete_owner" on project_links for delete to authenticated
  using (is_project_member(project_id) and (is_staff() or created_by = auth.uid()));

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'project_links') then
    alter publication supabase_realtime add table project_links;
  end if;
end $$;

-- ===========================================================================
-- Accesos externos de cada proyecto (ver migrations/2026-10-10_accesos_externos.sql)
-- Solo admin y director. Nunca credenciales.
-- ===========================================================================

-- ¿Parece una credencial? (tokens conocidos, claves privadas, JWT, "password: …")
create or replace function looks_like_secret(t text)
returns boolean
language sql
immutable
as $$
  select coalesce(t, '') ~ '(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{30,}|xox[abprs]-[A-Za-z0-9-]{10,}|-----BEGIN|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})'
      or coalesce(t, '') ~* '(password|passwd|contrase(ñ|n)a|pwd)\s*[:=]'
      or coalesce(t, '') ~* '(api[ _-]?key|token|secret|clave)\s*[:=]\s*[A-Za-z0-9_\-]{12,}';
$$;

create table if not exists project_accesses (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  person text not null check (length(trim(person)) > 0),
  company text not null default '',
  system text not null check (length(trim(system)) > 0),
  level text not null check (level in ('lectura', 'escritura', 'admin', 'propietario')),
  granted_by uuid references profiles (id) on delete set null,
  granted_at date not null default current_date,
  revoked_at date,
  revoked_by uuid references profiles (id) on delete set null,
  -- p. ej. "GCP → IAM → quitar principal"
  revoke_how text not null default '',
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint project_accesses_no_secrets check (
    not looks_like_secret(person) and not looks_like_secret(company)
    and not looks_like_secret(system) and not looks_like_secret(revoke_how)
  )
);
create index if not exists project_accesses_project_idx on project_accesses (project_id);

alter table project_accesses enable row level security;
drop policy if exists "accesses_select_staff" on project_accesses;
drop policy if exists "accesses_insert_staff" on project_accesses;
drop policy if exists "accesses_update_staff" on project_accesses;
drop policy if exists "accesses_delete_staff" on project_accesses;
create policy "accesses_select_staff" on project_accesses for select to authenticated using (is_staff());
create policy "accesses_insert_staff" on project_accesses for insert to authenticated with check (is_staff());
create policy "accesses_update_staff" on project_accesses for update to authenticated using (is_staff()) with check (is_staff());
create policy "accesses_delete_staff" on project_accesses for delete to authenticated using (is_staff());

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'project_accesses') then
    alter publication supabase_realtime add table project_accesses;
  end if;
end $$;

-- ===========================================================================
-- Tareas al estilo Notion (ver migrations/2026-10-10_tareas_estilo_notion.sql)
-- ===========================================================================

create index if not exists tasks_project_position_idx on tasks (project_id, position);

create or replace function move_task(tid uuid, pos double precision)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  pid uuid;
begin
  select project_id into pid from tasks where id = tid;
  if pid is null or not is_project_member(pid) then
    raise exception 'No tienes acceso a esta tarea';
  end if;
  update tasks set position = pos where id = tid;
end;
$$;
grant execute on function move_task(uuid, double precision) to authenticated;

-- ===========================================================================
-- Proyectos de laboratorio (ver migrations/2026-10-11_proyectos_laboratorio.sql)
-- ===========================================================================

alter table projects drop constraint if exists projects_status_check;
alter table projects add constraint projects_status_check check (
  (kind = 'cliente' and status in ('descubrimiento', 'propuesta', 'presupuesto', 'desarrollo', 'testing', 'mantenimiento', 'pausado', 'cerrado'))
  or (kind = 'laboratorio' and status in ('idea', 'construccion', 'validacion', 'escalado', 'aparcado'))
);

alter table projects drop constraint if exists projects_lab_no_client;
alter table projects add constraint projects_lab_no_client check (kind = 'cliente' or client_id is null);

-- ===========================================================================
-- Fases de las tareas (ver migrations/2026-10-12_fases_tareas.sql)
-- done / in_progress se sincronizan solos con stage.
-- ===========================================================================

create or replace function trg_tasks_sync_stage()
returns trigger
language plpgsql
as $$
begin
  -- Alta sin fase explícita pero marcada como hecha / en curso (versiones
  -- antiguas de la app o scripts): la fase sale de esas marcas
  if tg_op = 'INSERT' and new.stage = 'backlog' and (new.done or new.in_progress) then
    new.stage := case when new.done then 'production' else 'doing' end;
  end if;

  if tg_op = 'INSERT' or new.stage is distinct from old.stage then
    -- Manda la fase
    new.done := new.stage = 'production';
    new.in_progress := new.stage = 'doing';
  elsif new.done is distinct from old.done or new.in_progress is distinct from old.in_progress then
    -- Alguien ha tocado done / in_progress directamente: se ajusta la fase
    new.stage := case
      when new.done then 'production'
      when new.in_progress then 'doing'
      when old.stage = 'production' or old.stage = 'doing' then 'backlog'
      else old.stage
    end;
  end if;

  if new.done and (tg_op = 'INSERT' or not old.done) then
    new.done_at := coalesce(new.done_at, now());
  elsif not new.done then
    new.done_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_tasks_sync_stage on tasks;
create trigger trg_tasks_sync_stage
  before insert or update on tasks
  for each row execute function trg_tasks_sync_stage();

-- ===========================================================================
-- Ideas de contenido de los proyectos de laboratorio (ver migrations/2026-10-13_ideas_contenido.sql)
-- ===========================================================================

create table if not exists content_ideas (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  text text not null check (length(trim(text)) > 0),
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists content_ideas_project_idx on content_ideas (project_id, created_at desc);

alter table content_ideas enable row level security;
drop policy if exists "ideas_select_member" on content_ideas;
drop policy if exists "ideas_insert_member" on content_ideas;
drop policy if exists "ideas_update_member" on content_ideas;
drop policy if exists "ideas_delete_member" on content_ideas;
create policy "ideas_select_member" on content_ideas for select to authenticated using (is_project_member(project_id));
create policy "ideas_insert_member" on content_ideas for insert to authenticated with check (is_project_member(project_id));
create policy "ideas_update_member" on content_ideas for update to authenticated
  using (is_project_member(project_id)) with check (is_project_member(project_id));
create policy "ideas_delete_member" on content_ideas for delete to authenticated using (is_project_member(project_id));

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'content_ideas') then
    alter publication supabase_realtime add table content_ideas;
  end if;
end $$;

-- ===========================================================================
-- Comentarios en las tareas (ver migrations/2026-10-14_comentarios_tareas.sql)
-- ===========================================================================

create table if not exists task_comments (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references tasks (id) on delete cascade,
  -- copia del proyecto de la tarea: para los permisos y para filtrar en vivo
  project_id uuid not null references projects (id) on delete cascade,
  author_id uuid references auth.users (id) on delete set null default auth.uid(),
  text text not null check (length(trim(text)) > 0),
  created_at timestamptz not null default now(),
  edited_at timestamptz
);
create index if not exists task_comments_task_idx on task_comments (task_id, created_at);
create index if not exists task_comments_project_idx on task_comments (project_id);

create table if not exists task_comment_reads (
  task_id uuid not null references tasks (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade default auth.uid(),
  last_read_at timestamptz not null default now(),
  primary key (task_id, user_id)
);

alter table task_comments enable row level security;
alter table task_comment_reads enable row level security;

drop policy if exists "task_comments_select" on task_comments;
drop policy if exists "task_comments_insert" on task_comments;
drop policy if exists "task_comments_update" on task_comments;
drop policy if exists "task_comments_delete" on task_comments;
create policy "task_comments_select" on task_comments for select to authenticated
  using (is_project_member(project_id));
create policy "task_comments_insert" on task_comments for insert to authenticated
  with check (
    is_project_member(project_id)
    and author_id = auth.uid()
    and exists (select 1 from tasks t where t.id = task_comments.task_id and t.project_id = task_comments.project_id)
  );
create policy "task_comments_update" on task_comments for update to authenticated
  using (is_project_member(project_id) and (author_id = auth.uid() or is_staff()))
  with check (is_project_member(project_id) and (author_id = auth.uid() or is_staff()));
create policy "task_comments_delete" on task_comments for delete to authenticated
  using (is_project_member(project_id) and (author_id = auth.uid() or is_staff()));

drop policy if exists "task_comment_reads_own" on task_comment_reads;
create policy "task_comment_reads_own" on task_comment_reads for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Actividad: "ha comentado en la tarea X"
create or replace function trg_activity_task_comments()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform log_activity(new.project_id, 'task_comment', jsonb_build_object(
    'task_id', new.task_id,
    'title', (select left(title, 200) from tasks where id = new.task_id),
    'text', left(new.text, 200)));
  return new;
end;
$$;
revoke execute on function trg_activity_task_comments() from public, authenticated, anon;

drop trigger if exists trg_activity_task_comments on task_comments;
create trigger trg_activity_task_comments
  after insert on task_comments
  for each row execute function trg_activity_task_comments();

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'task_comments') then
    alter publication supabase_realtime add table task_comments;
  end if;
end $$;

-- ===========================================================================
-- Empresas privadas de Comercial (ver migrations/2026-10-20_prospeccion_privada.sql)
-- Sustituye las políticas de prospects y prospect_events de más arriba.
-- ===========================================================================

create index if not exists prospects_private_idx on prospects (is_private) where is_private;

-- 2) ¿Puede la persona actual ver esta empresa? (acceso a Comercial y, si es
--    privada, ser admin). Para los permisos del historial.
create or replace function can_see_prospect(pid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select has_sales_access() and exists (
    select 1 from prospects p where p.id = pid and (not p.is_private or is_admin())
  );
$$;
grant execute on function can_see_prospect(uuid) to authenticated;

-- 3) Permisos de prospects
drop policy if exists "prospects_select_sales" on prospects;
drop policy if exists "prospects_insert_sales" on prospects;
drop policy if exists "prospects_update_sales" on prospects;
create policy "prospects_select_sales" on prospects for select to authenticated
  using (has_sales_access() and (not is_private or is_admin()));
create policy "prospects_insert_sales" on prospects for insert to authenticated
  with check (has_sales_access() and (not is_private or is_admin()));
create policy "prospects_update_sales" on prospects for update to authenticated
  using (has_sales_access() and (not is_private or is_admin()))
  with check (has_sales_access() and (not is_private or is_admin()));
-- (borrar sigue siendo solo de admin: prospects_delete_admin)

-- 4) Permisos del historial: los de la empresa padre
drop policy if exists "prospect_events_select_sales" on prospect_events;
drop policy if exists "prospect_events_insert_note" on prospect_events;
drop policy if exists "prospect_events_update_note" on prospect_events;
drop policy if exists "prospect_events_delete_note" on prospect_events;
create policy "prospect_events_select_sales" on prospect_events for select to authenticated
  using (can_see_prospect(prospect_id));
create policy "prospect_events_insert_note" on prospect_events for insert to authenticated
  with check (can_see_prospect(prospect_id) and kind = 'note' and actor_id = auth.uid());
create policy "prospect_events_update_note" on prospect_events for update to authenticated
  using (can_see_prospect(prospect_id) and kind = 'note' and (actor_id = auth.uid() or is_admin()))
  with check (can_see_prospect(prospect_id) and kind = 'note' and (actor_id = auth.uid() or is_admin()));
create policy "prospect_events_delete_note" on prospect_events for delete to authenticated
  using (can_see_prospect(prospect_id) and kind = 'note' and (actor_id = auth.uid() or is_admin()));

-- 5) Red de seguridad: la marca solo la toca admin, y una privada no puede
--    llevarla alguien con rol comercial
create or replace function trg_prospects_privacy()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' and new.is_private and not is_admin())
     or (tg_op = 'UPDATE' and new.is_private is distinct from old.is_private and not is_admin()) then
    raise exception 'Solo un admin puede marcar o desmarcar una empresa como privada';
  end if;
  if new.is_private and new.owner_id is not null
     and exists (select 1 from profiles where id = new.owner_id and role = 'comercial') then
    raise exception 'Una empresa privada no puede tener como responsable a alguien con rol comercial';
  end if;
  return new;
end;
$$;
revoke execute on function trg_prospects_privacy() from public, authenticated, anon;

drop trigger if exists trg_prospects_privacy on prospects;
create trigger trg_prospects_privacy
  before insert or update on prospects
  for each row execute function trg_prospects_privacy();

-- ===========================================================================
-- Finanzas: solo propietarios con sesión aal2 (ver migrations/2026-10-22_finanzas.sql)
-- La lista de propietarios (owners) se rellena a mano en el SQL Editor.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1) Propietarios
-- ---------------------------------------------------------------------------
create table if not exists owners (
  user_id uuid primary key references auth.users (id) on delete cascade,
  added_at timestamptz not null default now()
);
alter table owners enable row level security;
-- Sin políticas a propósito. Y sin permisos para los roles de la API.
revoke all on owners from anon, authenticated;

create or replace function is_owner()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (select 1 from owners where user_id = auth.uid());
$$;
revoke execute on function is_owner() from public, anon;
grant execute on function is_owner() to authenticated;

-- Propietario y con la sesión verificada en dos pasos
create or replace function can_see_finance()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select is_owner() and coalesce(auth.jwt() ->> 'aal', '') = 'aal2';
$$;
revoke execute on function can_see_finance() from public, anon;
grant execute on function can_see_finance() to authenticated;

-- ---------------------------------------------------------------------------
-- 2) Tablas
-- ---------------------------------------------------------------------------
create table if not exists fin_settings (
  id smallint primary key default 1 check (id = 1),
  fx_usd_eur numeric(8, 4) not null default 0.92 check (fx_usd_eur > 0),
  updated_at timestamptz not null default now()
);

create table if not exists fin_projects (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  status text not null default 'activo' check (status in ('activo', 'cerrado')),
  -- enlace opcional a un proyecto del OPS
  project_id uuid references projects (id) on delete set null,
  -- implementación (precio acordado en €)
  agreed_eur numeric(12, 2) not null default 0,
  collected_eur numeric(12, 2) not null default 0,
  impl_note text not null default '',
  -- coste dev: en USD o en € (uno de los dos)
  dev_usd numeric(12, 2),
  dev_eur numeric(12, 2),
  dev_who text not null default '',
  dev_paid boolean not null default false,
  dev_note text not null default '',
  position integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint fin_projects_dev_one check (dev_usd is null or dev_eur is null)
);

-- Recurrencia: 0, 1 o 2 tramos por proyecto (p. ej. "meses 1-6" y "mes 7+")
create table if not exists fin_recurrences (
  id uuid primary key default gen_random_uuid(),
  fin_project_id uuid not null references fin_projects (id) on delete cascade,
  slot smallint not null check (slot in (1, 2)),
  title text not null default '',
  client_eur_month numeric(12, 2) not null default 0,
  dev_usd_month numeric(12, 2) not null default 0,
  dev_txt text not null default '',
  infra_eur_month numeric(12, 2) not null default 0,
  active boolean not null default false,
  unique (fin_project_id, slot)
);

create table if not exists fin_invoices (
  id uuid primary key default gen_random_uuid(),
  number text not null default '', -- puede repetirse entre series
  client text not null default '',
  concept text not null default '',
  date date not null,
  eur numeric(12, 2) not null default 0,
  usd numeric(12, 2),
  usd_received numeric(12, 2),
  aprox text, -- importe aproximado (p. ej. "≈ al cambio del día")
  kind text not null default 'implementacion' check (kind in ('implementacion', 'mensualidad')),
  status text not null default 'pendiente' check (status in ('cobrada', 'pendiente', 'parcial', 'abono')),
  date_txt text, -- fecha mostrada en texto, si hace falta
  created_at timestamptz not null default now()
);
create index if not exists fin_invoices_date_idx on fin_invoices (date desc);

create table if not exists fin_receivables (
  id uuid primary key default gen_random_uuid(),
  project text not null default '',
  concept text not null default '',
  eur numeric(12, 2) not null default 0,
  invoiced boolean not null default false,
  in_kpi boolean not null default true,
  position integer not null default 0,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- 3) Permisos: solo propietarios con sesión aal2. Nada para anon.
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['fin_settings', 'fin_projects', 'fin_recurrences', 'fin_invoices', 'fin_receivables'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('drop policy if exists %I on %I', t || '_owner_all', t);
    execute format(
      'create policy %I on %I for all to authenticated using (can_see_finance()) with check (can_see_finance())',
      t || '_owner_all', t);
  end loop;
end $$;

-- Fuera de Realtime (por si alguna se hubiera añadido)
do $$
declare
  t text;
begin
  foreach t in array array['fin_settings', 'fin_projects', 'fin_recurrences', 'fin_invoices', 'fin_receivables'] loop
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
      execute format('alter publication supabase_realtime drop table %I', t);
    end if;
  end loop;
end $$;

insert into fin_settings (id) values (1) on conflict (id) do nothing;

-- ============================================================================
-- Finanzas · previsión (migración 2026-10-23_finanzas_prevision.sql)
-- ============================================================================
-- ---------------------------------------------------------------------------
-- 1) Mensualidades con calendario
-- ---------------------------------------------------------------------------
alter table fin_recurrences add column if not exists start_month text
  constraint fin_recurrences_start_fmt check (start_month is null or start_month ~ '^\d{4}-(0[1-9]|1[0-2])$');
alter table fin_recurrences add column if not exists end_month text
  constraint fin_recurrences_end_fmt check (end_month is null or end_month ~ '^\d{4}-(0[1-9]|1[0-2])$');
alter table fin_recurrences add column if not exists billing_day smallint
  constraint fin_recurrences_day check (billing_day is null or billing_day between 1 and 31);
alter table fin_recurrences add column if not exists method text
  constraint fin_recurrences_method check (method is null or method in ('stripe', 'transferencia', 'otro'));

do $$
begin
  if not exists (select 1 from information_schema.columns where table_name = 'fin_recurrences' and column_name = 'status') then
    alter table fin_recurrences add column status text not null default 'por_activar'
      constraint fin_recurrences_status check (status in ('activa', 'por_activar', 'cancelada'));
    update fin_recurrences set status = case when active then 'activa' else 'por_activar' end;
  end if;
end $$;

-- active ⇄ status (solo toca la propia fila; sin actividad ni correos)
create or replace function trg_fin_recurrences_status()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if new.status = 'por_activar' and new.active then
      new.status := 'activa';
    end if;
    new.active := new.status = 'activa';
  elsif new.status is distinct from old.status then
    new.active := new.status = 'activa';
  elsif new.active is distinct from old.active then
    new.status := case when new.active then 'activa'
                       when old.status = 'cancelada' then 'cancelada'
                       else 'por_activar' end;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_fin_recurrences_status on fin_recurrences;
create trigger trg_fin_recurrences_status
  before insert or update on fin_recurrences
  for each row execute function trg_fin_recurrences_status();

-- ---------------------------------------------------------------------------
-- 2) Movimientos programados
-- ---------------------------------------------------------------------------
create table if not exists fin_scheduled (
  id uuid primary key default gen_random_uuid(),
  direction text not null check (direction in ('entrada', 'salida')),
  concept text not null default '',
  counterparty text not null default '',
  fin_project_id uuid references fin_projects (id) on delete set null,
  amount_eur numeric(12, 2),
  amount_usd numeric(12, 2),
  frequency text not null default 'unica' check (frequency in ('unica', 'mensual', 'trimestral')),
  date date not null, -- la única, o el primer cargo
  end_date date,
  certainty text not null default 'confirmado' check (certainty in ('confirmado', 'probable')),
  probability smallint check (probability is null or probability between 0 and 100),
  note text not null default '',
  -- una única ya pagada / facturada deja de salir en la previsión
  closed boolean not null default false,
  created_at timestamptz not null default now(),
  constraint fin_scheduled_one_amount check ((amount_eur is null) <> (amount_usd is null))
);
create index if not exists fin_scheduled_date_idx on fin_scheduled (date);
alter table fin_scheduled enable row level security;

-- ---------------------------------------------------------------------------
-- 3) Pagos hechos (salidas reales)
-- ---------------------------------------------------------------------------
create table if not exists fin_payments_out (
  id uuid primary key default gen_random_uuid(),
  date date not null,
  concept text not null default '',
  counterparty text not null default '',
  amount_eur numeric(12, 2),
  amount_usd numeric(12, 2),
  fin_project_id uuid references fin_projects (id) on delete set null,
  kind text not null default 'otro' check (kind in ('dev', 'comision', 'comercial', 'gasto_fijo', 'otro')),
  -- si salda una cuota de un programado: cuál y de qué fecha
  scheduled_id uuid references fin_scheduled (id) on delete set null,
  period date,
  created_at timestamptz not null default now(),
  constraint fin_payments_out_one_amount check ((amount_eur is null) <> (amount_usd is null))
);
create index if not exists fin_payments_out_date_idx on fin_payments_out (date desc);
alter table fin_payments_out enable row level security;

-- ---------------------------------------------------------------------------
-- 4) Facturas: proyecto y programado que facturan
-- ---------------------------------------------------------------------------
alter table fin_invoices add column if not exists fin_project_id uuid references fin_projects (id) on delete set null;
alter table fin_invoices add column if not exists scheduled_id uuid references fin_scheduled (id) on delete set null;
alter table fin_invoices add column if not exists scheduled_period date;

-- ---------------------------------------------------------------------------
-- 5) Permisos: solo propietarios con sesión aal2. Nada para anon. Sin Realtime.
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['fin_scheduled', 'fin_payments_out'] loop
    execute format('alter table %I enable row level security', t);
    execute format('alter table %I force row level security', t);
    execute format('revoke all on %I from anon', t);
    execute format('drop policy if exists %I on %I', t || '_owner_all', t);
    execute format(
      'create policy %I on %I for all to authenticated using (can_see_finance()) with check (can_see_finance())',
      t || '_owner_all', t);
  end loop;
  foreach t in array array['fin_settings', 'fin_projects', 'fin_recurrences', 'fin_invoices', 'fin_receivables', 'fin_scheduled', 'fin_payments_out'] loop
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
      execute format('alter publication supabase_realtime drop table %I', t);
    end if;
  end loop;
end $$;

-- Finanzas · tipo de salida en los programados (migración 2026-10-24_finanzas_tipo_salida.sql)
alter table fin_scheduled add column if not exists kind text not null default 'otro';
alter table fin_scheduled drop constraint if exists fin_scheduled_kind;
alter table fin_scheduled add constraint fin_scheduled_kind
  check (kind in ('dev', 'comision', 'comercial', 'gasto_fijo', 'infra', 'otro'));

alter table fin_payments_out drop constraint if exists fin_payments_out_kind_check;
alter table fin_payments_out add constraint fin_payments_out_kind_check
  check (kind in ('dev', 'comision', 'comercial', 'gasto_fijo', 'infra', 'otro'));

update fin_scheduled s
   set kind = p.kind
  from (
    select distinct on (scheduled_id) scheduled_id, kind
      from fin_payments_out
     where scheduled_id is not null and kind <> 'otro'
     order by scheduled_id, date desc
  ) p
 where p.scheduled_id = s.id and s.kind = 'otro';

-- Finanzas · que se mantenga solo (migración 2026-10-25_finanzas_automatico.sql)
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- 1) Mensualidades: customer de Stripe y días de pago
-- ---------------------------------------------------------------------------
alter table fin_recurrences add column if not exists stripe_customer_id text;
alter table fin_recurrences add column if not exists payment_terms_days smallint not null default 0;
alter table fin_recurrences drop constraint if exists fin_recurrences_terms;
alter table fin_recurrences add constraint fin_recurrences_terms check (payment_terms_days between 0 and 365);
create index if not exists fin_recurrences_stripe_idx on fin_recurrences (stripe_customer_id);

-- ---------------------------------------------------------------------------
-- 2) Programados: anual y cuotas saltadas
-- ---------------------------------------------------------------------------
alter table fin_scheduled drop constraint if exists fin_scheduled_frequency_check;
alter table fin_scheduled add constraint fin_scheduled_frequency_check
  check (frequency in ('unica', 'mensual', 'trimestral', 'anual'));
alter table fin_scheduled add column if not exists skipped date[] not null default '{}';

-- ---------------------------------------------------------------------------
-- 3) Facturas de Stripe
-- ---------------------------------------------------------------------------
alter table fin_invoices add column if not exists stripe_invoice_id text;
create unique index if not exists fin_invoices_stripe_uidx on fin_invoices (stripe_invoice_id);

create table if not exists fin_stripe_pending (
  id uuid primary key default gen_random_uuid(),
  stripe_invoice_id text not null unique,
  customer_id text not null default '',
  customer_name text not null default '',
  number text not null default '',
  concept text not null default '',
  amount numeric(12, 2) not null,
  currency text not null default 'eur',
  paid_date date not null,
  created_at timestamptz not null default now()
);
alter table fin_stripe_pending enable row level security;

create table if not exists fin_secrets (
  key text primary key,
  value text not null
);
alter table fin_secrets enable row level security;

-- ---------------------------------------------------------------------------
-- 4) Permisos
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  -- Tablas de propietarios (igual que el resto de fin_*)
  execute 'alter table fin_stripe_pending force row level security';
  execute 'revoke all on fin_stripe_pending from anon';
  execute 'drop policy if exists fin_stripe_pending_owner_all on fin_stripe_pending';
  execute 'create policy fin_stripe_pending_owner_all on fin_stripe_pending for all to authenticated '
       || 'using (can_see_finance()) with check (can_see_finance())';

  -- Secretos: nadie desde la API (ni propietarios)
  execute 'alter table fin_secrets force row level security';
  execute 'revoke all on fin_secrets from anon, authenticated';

  -- La función del webhook corre como su dueño (postgres). Como las tablas
  -- fin_* fuerzan RLS también para el dueño, se le da paso explícito; no
  -- cambia nada para anon ni authenticated.
  foreach t in array array['fin_secrets', 'fin_settings', 'fin_projects', 'fin_recurrences', 'fin_invoices', 'fin_stripe_pending'] loop
    execute format('drop policy if exists %I on %I', t || '_definer', t);
    execute format('create policy %I on %I for all to postgres using (true) with check (true)', t || '_definer', t);
  end loop;

  foreach t in array array['fin_stripe_pending', 'fin_secrets'] loop
    if exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = t) then
      execute format('alter publication supabase_realtime drop table %I', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 5) Webhook de Stripe: invoice.paid → factura cobrada (mensualidad)
-- ---------------------------------------------------------------------------
create or replace function fin_stripe_webhook(p_payload text, p_signature text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_secret text;
  v_t text;
  v_sigs text[];
  v_event jsonb;
  v_inv jsonb;
  v_id text;
  v_customer text;
  v_amount numeric;
  v_cur text;
  v_fx numeric;
  v_date date;
  v_num text;
  v_concept text;
  v_rec record;
begin
  -- Firma: cabecera "t=…,v1=…[,v1=…]"; HMAC-SHA256 de "t.payload"; 5 min de margen
  select value into v_secret from fin_secrets where key = 'stripe_webhook_secret';
  if v_secret is null then
    return 'sin_secreto';
  end if;
  select max(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 't'),
         array_agg(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 'v1')
    into v_t, v_sigs
    from unnest(string_to_array(coalesce(p_signature, ''), ',')) x;
  if v_t is null or v_t !~ '^\d{1,12}$' or v_sigs is null then
    return 'firma_invalida';
  end if;
  if abs(extract(epoch from now()) - v_t::bigint) > 300 then
    return 'firma_caducada';
  end if;
  if not encode(hmac(convert_to(v_t || '.' || p_payload, 'UTF8'), convert_to(v_secret, 'UTF8'), 'sha256'), 'hex') = any (v_sigs) then
    return 'firma_invalida';
  end if;

  v_event := p_payload::jsonb;
  if v_event ->> 'type' is distinct from 'invoice.paid' then
    return 'ignorado';
  end if;
  v_inv := v_event -> 'data' -> 'object';
  v_id := v_inv ->> 'id';
  v_amount := coalesce((v_inv ->> 'amount_paid')::numeric, 0) / 100;
  if v_id is null or v_amount <= 0 then
    return 'ignorado';
  end if;
  if exists (select 1 from fin_invoices where stripe_invoice_id = v_id)
     or exists (select 1 from fin_stripe_pending where stripe_invoice_id = v_id) then
    return 'duplicado';
  end if;

  v_customer := coalesce(v_inv ->> 'customer', '');
  v_cur := lower(coalesce(v_inv ->> 'currency', 'eur'));
  v_date := (to_timestamp(coalesce((v_inv -> 'status_transitions' ->> 'paid_at')::bigint, (v_inv ->> 'created')::bigint))
             at time zone 'Europe/Madrid')::date;
  -- Serie S con el correlativo de Stripe ("XXXX-0004" → "S0004")
  v_num := coalesce(v_inv ->> 'number', '');
  v_num := 'S' || case when v_num ~ '-\d+$' then lpad(substring(v_num from '-(\d+)$'), 4, '0') else v_num end;
  v_concept := coalesce(nullif(v_inv -> 'lines' -> 'data' -> 0 ->> 'description', ''), 'Mensualidad (Stripe)');

  select r.fin_project_id, p.name
    into v_rec
    from fin_recurrences r
    join fin_projects p on p.id = r.fin_project_id
   where v_customer <> '' and r.stripe_customer_id = v_customer
   order by (r.status = 'activa') desc, r.slot
   limit 1;

  if not found then
    insert into fin_stripe_pending (stripe_invoice_id, customer_id, customer_name, number, concept, amount, currency, paid_date)
    values (v_id, v_customer, coalesce(v_inv ->> 'customer_name', v_inv ->> 'customer_email', ''), v_num, v_concept,
            v_amount, v_cur, v_date)
    on conflict (stripe_invoice_id) do nothing;
    return 'sin_vincular';
  end if;

  select fx_usd_eur into v_fx from fin_settings where id = 1;
  insert into fin_invoices (number, client, concept, date, eur, usd, kind, status, fin_project_id, stripe_invoice_id)
  values (v_num, v_rec.name, v_concept, v_date,
          case when v_cur = 'usd' then round(v_amount * coalesce(v_fx, 0.92), 2) else v_amount end,
          case when v_cur = 'usd' then v_amount end,
          'mensualidad', 'cobrada', v_rec.fin_project_id, v_id)
  on conflict do nothing;
  return 'ok';
exception
  when invalid_text_representation or invalid_parameter_value then
    return 'payload_invalido';
end;
$$;

revoke all on function fin_stripe_webhook(text, text) from public, anon, authenticated, service_role;
grant execute on function fin_stripe_webhook(text, text) to anon;

-- Finanzas · cobros con Payment Links (migración 2026-10-26_finanzas_payment_links.sql)
alter table fin_recurrences add column if not exists stripe_payment_link text;
alter table fin_recurrences add column if not exists stripe_email text;
create index if not exists fin_recurrences_plink_idx on fin_recurrences (stripe_payment_link);

alter table fin_stripe_pending add column if not exists payment_link text not null default '';
alter table fin_stripe_pending add column if not exists email text not null default '';

create or replace function fin_stripe_webhook(p_payload text, p_signature text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_secret text;
  v_t text;
  v_sigs text[];
  v_event jsonb;
  v_type text;
  v_obj jsonb;
  v_id text;
  v_customer text;
  v_email text;
  v_plink text;
  v_amount numeric;
  v_cur text;
  v_fx numeric;
  v_date date;
  v_num text;
  v_concept text;
  v_name text;
  v_rec record;
begin
  -- Firma: cabecera "t=…,v1=…[,v1=…]"; HMAC-SHA256 de "t.payload"; 5 min de margen
  select value into v_secret from fin_secrets where key = 'stripe_webhook_secret';
  if v_secret is null then
    return 'sin_secreto';
  end if;
  select max(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 't'),
         array_agg(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 'v1')
    into v_t, v_sigs
    from unnest(string_to_array(coalesce(p_signature, ''), ',')) x;
  if v_t is null or v_t !~ '^\d{1,12}$' or v_sigs is null then
    return 'firma_invalida';
  end if;
  if abs(extract(epoch from now()) - v_t::bigint) > 300 then
    return 'firma_caducada';
  end if;
  if not encode(hmac(convert_to(v_t || '.' || p_payload, 'UTF8'), convert_to(v_secret, 'UTF8'), 'sha256'), 'hex') = any (v_sigs) then
    return 'firma_invalida';
  end if;

  v_event := p_payload::jsonb;
  v_type := v_event ->> 'type';
  v_obj := v_event -> 'data' -> 'object';

  if v_type = 'invoice.paid' then
    -- Suscripciones (también las creadas desde un Payment Link)
    v_id := v_obj ->> 'id';
    v_amount := coalesce((v_obj ->> 'amount_paid')::numeric, 0) / 100;
    v_customer := coalesce(v_obj ->> 'customer', '');
    v_email := coalesce(v_obj ->> 'customer_email', '');
    v_name := coalesce(v_obj ->> 'customer_name', '');
    v_plink := '';
    v_date := (to_timestamp(coalesce((v_obj -> 'status_transitions' ->> 'paid_at')::bigint, (v_obj ->> 'created')::bigint))
               at time zone 'Europe/Madrid')::date;
    -- Serie S con el correlativo de Stripe ("XXXX-0004" → "S0004")
    v_num := coalesce(v_obj ->> 'number', '');
    v_num := 'S' || case when v_num ~ '-\d+$' then lpad(substring(v_num from '-(\d+)$'), 4, '0') else v_num end;
    v_concept := coalesce(nullif(v_obj -> 'lines' -> 'data' -> 0 ->> 'description', ''), 'Mensualidad (Stripe)');
  elsif v_type in ('checkout.session.completed', 'checkout.session.async_payment_succeeded') then
    -- Pagos únicos por Payment Link. Si hay factura o es suscripción, ya entra por invoice.paid.
    if v_obj ->> 'payment_status' is distinct from 'paid'
       or v_obj ->> 'mode' = 'subscription'
       or v_obj ->> 'invoice' is not null then
      return 'ignorado';
    end if;
    v_id := v_obj ->> 'id';
    v_amount := coalesce((v_obj ->> 'amount_total')::numeric, 0) / 100;
    v_customer := coalesce(v_obj ->> 'customer', '');
    v_email := coalesce(v_obj -> 'customer_details' ->> 'email', v_obj ->> 'customer_email', '');
    v_name := coalesce(v_obj -> 'customer_details' ->> 'name', '');
    v_plink := coalesce(v_obj ->> 'payment_link', '');
    v_date := (to_timestamp((v_obj ->> 'created')::bigint) at time zone 'Europe/Madrid')::date;
    v_num := 'S-' || right(v_id, 8);
    v_concept := 'Mensualidad (enlace de pago Stripe)';
  else
    return 'ignorado';
  end if;

  if v_id is null or v_amount <= 0 then
    return 'ignorado';
  end if;
  if exists (select 1 from fin_invoices where stripe_invoice_id = v_id)
     or exists (select 1 from fin_stripe_pending where stripe_invoice_id = v_id) then
    return 'duplicado';
  end if;
  v_cur := lower(coalesce(v_obj ->> 'currency', 'eur'));

  -- Vincular: por Payment Link, si no por customer, si no por email
  select r.fin_project_id, p.name
    into v_rec
    from fin_recurrences r
    join fin_projects p on p.id = r.fin_project_id
   where r.status <> 'cancelada'
     and ((v_plink <> '' and r.stripe_payment_link = v_plink)
       or (v_customer <> '' and r.stripe_customer_id = v_customer)
       or (v_email <> '' and lower(r.stripe_email) = lower(v_email)))
   order by (v_plink <> '' and r.stripe_payment_link = v_plink) desc,
            (v_customer <> '' and r.stripe_customer_id = v_customer) desc,
            (r.status = 'activa') desc,
            r.slot
   limit 1;

  if not found then
    insert into fin_stripe_pending (stripe_invoice_id, customer_id, customer_name, number, concept, amount, currency, paid_date,
                                    payment_link, email)
    values (v_id, v_customer, coalesce(nullif(v_name, ''), v_email), v_num, v_concept, v_amount, v_cur, v_date, v_plink, v_email)
    on conflict (stripe_invoice_id) do nothing;
    return 'sin_vincular';
  end if;

  select fx_usd_eur into v_fx from fin_settings where id = 1;
  insert into fin_invoices (number, client, concept, date, eur, usd, kind, status, fin_project_id, stripe_invoice_id)
  values (v_num, v_rec.name, v_concept, v_date,
          case when v_cur = 'usd' then round(v_amount * coalesce(v_fx, 0.92), 2) else v_amount end,
          case when v_cur = 'usd' then v_amount end,
          'mensualidad', 'cobrada', v_rec.fin_project_id, v_id)
  on conflict do nothing;
  return 'ok';
exception
  when invalid_text_representation or invalid_parameter_value then
    return 'payload_invalido';
end;
$$;

revoke all on function fin_stripe_webhook(text, text) from public, anon, authenticated, service_role;
grant execute on function fin_stripe_webhook(text, text) to anon;

-- Seguir las actualizaciones de un proyecto (migración 2026-10-27_seguir_actualizaciones.sql)
create table if not exists project_follows (
  project_id uuid not null references projects (id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (project_id, user_id)
);
alter table project_follows enable row level security;
revoke all on project_follows from anon;

drop policy if exists project_follows_select_own on project_follows;
create policy project_follows_select_own on project_follows for select to authenticated
  using (user_id = auth.uid());
drop policy if exists project_follows_insert_own on project_follows;
create policy project_follows_insert_own on project_follows for insert to authenticated
  with check (user_id = auth.uid() and is_project_member(project_id));
drop policy if exists project_follows_delete_own on project_follows;
create policy project_follows_delete_own on project_follows for delete to authenticated
  using (user_id = auth.uid());

-- Misma regla de acceso que is_project_member, pero para cada seguidor
create or replace function project_update_recipients(pid uuid)
returns setof uuid
language sql
security definer
set search_path = public
stable
as $$
  select f.user_id
    from project_follows f
    join profiles pr on pr.id = f.user_id
    join projects p on p.id = f.project_id
   where f.project_id = pid
     and is_project_member(pid)
     and f.user_id <> auth.uid()
     and (pr.role in ('admin', 'director')
          or (pr.role = 'developer' and (p.owner_id = f.user_id or f.user_id = any (p.developer_ids))));
$$;

revoke all on function project_update_recipients(uuid) from public, anon;
grant execute on function project_update_recipients(uuid) to authenticated;

-- Finanzas · fecha de cobro (migración 2026-10-28_finanzas_fecha_cobro.sql)
alter table fin_invoices add column if not exists paid_date date;

create or replace function fin_stripe_webhook(p_payload text, p_signature text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_secret text;
  v_t text;
  v_sigs text[];
  v_event jsonb;
  v_type text;
  v_obj jsonb;
  v_id text;
  v_customer text;
  v_email text;
  v_plink text;
  v_amount numeric;
  v_cur text;
  v_fx numeric;
  v_date date;      -- fecha de cobro (caja)
  v_inv_date date;  -- fecha de la factura
  v_num text;
  v_concept text;
  v_name text;
  v_rec record;
begin
  -- Firma: cabecera "t=…,v1=…[,v1=…]"; HMAC-SHA256 de "t.payload"; 5 min de margen
  select value into v_secret from fin_secrets where key = 'stripe_webhook_secret';
  if v_secret is null then
    return 'sin_secreto';
  end if;
  select max(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 't'),
         array_agg(split_part(trim(x), '=', 2)) filter (where split_part(trim(x), '=', 1) = 'v1')
    into v_t, v_sigs
    from unnest(string_to_array(coalesce(p_signature, ''), ',')) x;
  if v_t is null or v_t !~ '^\d{1,12}$' or v_sigs is null then
    return 'firma_invalida';
  end if;
  if abs(extract(epoch from now()) - v_t::bigint) > 300 then
    return 'firma_caducada';
  end if;
  if not encode(hmac(convert_to(v_t || '.' || p_payload, 'UTF8'), convert_to(v_secret, 'UTF8'), 'sha256'), 'hex') = any (v_sigs) then
    return 'firma_invalida';
  end if;

  v_event := p_payload::jsonb;
  v_type := v_event ->> 'type';
  v_obj := v_event -> 'data' -> 'object';

  if v_type = 'invoice.paid' then
    -- Suscripciones (también las creadas desde un Payment Link)
    v_id := v_obj ->> 'id';
    v_amount := coalesce((v_obj ->> 'amount_paid')::numeric, 0) / 100;
    v_customer := coalesce(v_obj ->> 'customer', '');
    v_email := coalesce(v_obj ->> 'customer_email', '');
    v_name := coalesce(v_obj ->> 'customer_name', '');
    v_plink := '';
    v_date := (to_timestamp(coalesce((v_obj -> 'status_transitions' ->> 'paid_at')::bigint, (v_obj ->> 'created')::bigint))
               at time zone 'Europe/Madrid')::date;
    v_inv_date := coalesce((to_timestamp((v_obj ->> 'created')::bigint) at time zone 'Europe/Madrid')::date, v_date);
    -- Serie S con el correlativo de Stripe ("XXXX-0004" → "S0004")
    v_num := coalesce(v_obj ->> 'number', '');
    v_num := 'S' || case when v_num ~ '-\d+$' then lpad(substring(v_num from '-(\d+)$'), 4, '0') else v_num end;
    v_concept := coalesce(nullif(v_obj -> 'lines' -> 'data' -> 0 ->> 'description', ''), 'Mensualidad (Stripe)');
  elsif v_type in ('checkout.session.completed', 'checkout.session.async_payment_succeeded') then
    -- Pagos únicos por Payment Link. Si hay factura o es suscripción, ya entra por invoice.paid.
    if v_obj ->> 'payment_status' is distinct from 'paid'
       or v_obj ->> 'mode' = 'subscription'
       or v_obj ->> 'invoice' is not null then
      return 'ignorado';
    end if;
    v_id := v_obj ->> 'id';
    v_amount := coalesce((v_obj ->> 'amount_total')::numeric, 0) / 100;
    v_customer := coalesce(v_obj ->> 'customer', '');
    v_email := coalesce(v_obj -> 'customer_details' ->> 'email', v_obj ->> 'customer_email', '');
    v_name := coalesce(v_obj -> 'customer_details' ->> 'name', '');
    v_plink := coalesce(v_obj ->> 'payment_link', '');
    v_date := (to_timestamp((v_obj ->> 'created')::bigint) at time zone 'Europe/Madrid')::date;
    v_inv_date := v_date;
    v_num := 'S-' || right(v_id, 8);
    v_concept := 'Mensualidad (enlace de pago Stripe)';
  else
    return 'ignorado';
  end if;

  if v_id is null or v_amount <= 0 then
    return 'ignorado';
  end if;
  if exists (select 1 from fin_invoices where stripe_invoice_id = v_id)
     or exists (select 1 from fin_stripe_pending where stripe_invoice_id = v_id) then
    return 'duplicado';
  end if;
  v_cur := lower(coalesce(v_obj ->> 'currency', 'eur'));

  -- Vincular: por Payment Link, si no por customer, si no por email
  select r.fin_project_id, p.name
    into v_rec
    from fin_recurrences r
    join fin_projects p on p.id = r.fin_project_id
   where r.status <> 'cancelada'
     and ((v_plink <> '' and r.stripe_payment_link = v_plink)
       or (v_customer <> '' and r.stripe_customer_id = v_customer)
       or (v_email <> '' and lower(r.stripe_email) = lower(v_email)))
   order by (v_plink <> '' and r.stripe_payment_link = v_plink) desc,
            (v_customer <> '' and r.stripe_customer_id = v_customer) desc,
            (r.status = 'activa') desc,
            r.slot
   limit 1;

  if not found then
    insert into fin_stripe_pending (stripe_invoice_id, customer_id, customer_name, number, concept, amount, currency, paid_date,
                                    payment_link, email)
    values (v_id, v_customer, coalesce(nullif(v_name, ''), v_email), v_num, v_concept, v_amount, v_cur, v_date, v_plink, v_email)
    on conflict (stripe_invoice_id) do nothing;
    return 'sin_vincular';
  end if;

  select fx_usd_eur into v_fx from fin_settings where id = 1;
  insert into fin_invoices (number, client, concept, date, paid_date, eur, usd, kind, status, fin_project_id, stripe_invoice_id)
  values (v_num, v_rec.name, v_concept, v_inv_date, v_date,
          case when v_cur = 'usd' then round(v_amount * coalesce(v_fx, 0.92), 2) else v_amount end,
          case when v_cur = 'usd' then v_amount end,
          'mensualidad', 'cobrada', v_rec.fin_project_id, v_id)
  on conflict do nothing;
  return 'ok';
exception
  when invalid_text_representation or invalid_parameter_value then
    return 'payload_invalido';
end;
$$;

revoke all on function fin_stripe_webhook(text, text) from public, anon, authenticated, service_role;
grant execute on function fin_stripe_webhook(text, text) to anon;

-- ===========================================================================
-- Registro del arranque (ver migrations/2026-11-04_arranque.sql)
-- ===========================================================================


-- Qué se le ha vendido para arrancar: implementación (camino A) o
-- diagnóstico de pago (camino B). Null = aún sin decidir.
alter table projects add column if not exists onboarding_track text;
alter table projects drop constraint if exists projects_onboarding_track_check;
alter table projects add constraint projects_onboarding_track_check
  check (onboarding_track is null or onboarding_track in ('implementacion', 'diagnostico'));

create table if not exists project_onboarding_steps (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  step text not null check (step in ('propuesta', 'contrato', 'primer_pago', 'reunion_inicio')),
  -- Fecha en que quedó hecho; null = pendiente
  done_on date,
  done_by uuid references profiles (id) on delete set null,
  -- Por dónde se cerró
  channel text check (channel is null or channel in
    ('portal', 'correo', 'whatsapp', 'llamada', 'en_persona', 'stripe', 'banco', 'otro')),
  note text not null default '' check (char_length(note) <= 500),
  -- Documento de respaldo (p. ej. el contrato firmado), de Archivos del proyecto
  file_id uuid references files (id) on delete set null,
  -- Solo para la reunión de inicio: cuándo está agendada
  scheduled_at timestamptz,
  updated_by uuid references auth.users (id) on delete set null default auth.uid(),
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (project_id, step),
  constraint onboarding_steps_no_secrets check (not looks_like_secret(note))
);
create index if not exists project_onboarding_steps_project_idx on project_onboarding_steps (project_id);

create or replace function trg_onboarding_steps_touch()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  return new;
end;
$$;

drop trigger if exists trg_onboarding_steps_touch on project_onboarding_steps;
create trigger trg_onboarding_steps_touch
  before update on project_onboarding_steps
  for each row execute function trg_onboarding_steps_touch();

alter table project_onboarding_steps enable row level security;
revoke all on project_onboarding_steps from anon;

drop policy if exists "onboarding_select_staff" on project_onboarding_steps;
drop policy if exists "onboarding_insert_staff" on project_onboarding_steps;
drop policy if exists "onboarding_update_staff" on project_onboarding_steps;
drop policy if exists "onboarding_delete_staff" on project_onboarding_steps;
create policy "onboarding_select_staff" on project_onboarding_steps for select to authenticated using (is_staff());
create policy "onboarding_insert_staff" on project_onboarding_steps for insert to authenticated with check (is_staff());
create policy "onboarding_update_staff" on project_onboarding_steps for update to authenticated using (is_staff()) with check (is_staff());
create policy "onboarding_delete_staff" on project_onboarding_steps for delete to authenticated using (is_staff());

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'project_onboarding_steps') then
    alter publication supabase_realtime add table project_onboarding_steps;
  end if;
end $$;


-- ============================================================================
-- Migración: portal del cliente (vista del cliente, v1)
--
-- El portal es UNA sola app dentro del OPS (/portal). No se crea nada por
-- proyecto: cada cliente entra con su usuario y ve lo suyo, que sale solo de
-- lo que ya hay en el OPS (fase, siguiente paso para el cliente, equipo,
-- documentos marcados como visibles y su enlace de referidos).
--
-- Disparador (Eloi, 6 nov 2026): cuando un proyecto llega a "propuesta" (o ya
-- está más adelante) y su cliente aún no tiene acceso, el OPS le propone al
-- admin invitar a la persona de contacto. Un clic de confirmación → email con
-- enlace de acceso (sin contraseña). Los clientes de Ana no tienen portal.
--
-- SEGURIDAD (primera vez que entra gente de fuera):
--   · Rol nuevo 'cliente', ligado a profiles.client_id. NUNCA es miembro de
--     un proyecto: todas las políticas existentes (is_team, is_staff,
--     is_project_member, has_sales_access, can_see_finance, is_owner) ya lo
--     dejan fuera.
--   · El cliente no lee ninguna tabla directamente: todo lo que ve sale de la
--     función portal_home(), que devuelve solo campos pensados para él.
--   · Se tapan tres huecos que había:
--       1) profiles_select using (true): cualquiera autenticado veía a todo
--          el equipo. Ahora: el equipo ve al equipo, el admin también a las
--          personas de los clientes, y cada uno se ve a sí mismo.
--       2) Las cuentas nuevas nacían con rol 'developer'. Ahora nacen como
--          'cliente' sin empresa = no ven nada hasta que un admin les asigna
--          rol. Las invitaciones del equipo ya ponen el rol justo después.
--       3) Un usuario podía cambiar su propia fila: ahora client_id solo lo
--          cambia un admin (igual que el rol).
--
-- Ejecutar ANTES de publicar el código. Es idempotente.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Rol 'cliente' y su empresa
-- ---------------------------------------------------------------------------
alter table profiles drop constraint if exists profiles_role_check;
alter table profiles add constraint profiles_role_check
  check (role in ('admin', 'director', 'developer', 'comercial', 'cliente'));

alter table profiles add column if not exists client_id uuid references clients (id) on delete set null;
-- Última vez que abrió su portal (para saber con quién tirar de correo/WhatsApp)
alter table profiles add column if not exists portal_last_seen_at timestamptz;
create index if not exists profiles_client_id_idx on profiles (client_id);

-- Las cuentas nuevas nacen sin permisos
alter table profiles alter column role set default 'cliente';

create or replace function handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Sin empresa ni rol de equipo: no ve nada hasta que un admin le dé acceso
  insert into profiles (id, role) values (new.id, 'cliente')
  on conflict (id) do nothing;
  return new;
end;
$$;

-- Rol y empresa solo los cambia un admin
create or replace function validate_role_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.role is distinct from old.role or new.client_id is distinct from old.client_id then
    if not is_admin() then
      raise exception 'Solo un administrador puede cambiar roles';
    end if;
    if old.role = 'admin' and new.role <> 'admin'
       and (select count(*) from profiles where role = 'admin') <= 1 then
      raise exception 'No puedes quitar al único administrador';
    end if;
  end if;
  return new;
end;
$$;

-- Personas de Integraly (todo lo que no es cliente)
create or replace function is_internal()
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from profiles where id = auth.uid() and role in ('admin', 'director', 'developer', 'comercial')
  );
$$;
grant execute on function is_internal() to authenticated;

-- Hueco 1: perfiles
drop policy if exists "profiles_select" on profiles;
-- El admin también ve a las personas de los clientes (las invita él; la app
-- del equipo las filtra para que no salgan como equipo).
create policy "profiles_select" on profiles for select to authenticated
  using ((is_internal() and role <> 'cliente') or is_admin() or id = auth.uid());

-- ---------------------------------------------------------------------------
-- 2. Datos del portal en clientes, proyectos y archivos
-- ---------------------------------------------------------------------------
-- Código de referidos: va en el enlace (integralyaisolutions.com/contacto/?ref=…)
alter table clients add column if not exists referral_code text;
-- Idioma del portal de este cliente
alter table clients add column if not exists portal_lang text not null default 'es';
alter table clients drop constraint if exists clients_portal_lang_check;
alter table clients add constraint clients_portal_lang_check check (portal_lang in ('es', 'ca'));
-- Sin portal (clientes que entran por Ana: los atiende App Informàtica Gavà)
alter table clients add column if not exists portal_off boolean not null default false;

create or replace function portal_slug(t text)
returns text
language sql
immutable
as $$
  select trim(both '-' from regexp_replace(
    translate(lower(coalesce(t, '')),
      'áàäâãéèëêíìïîóòöôõúùüûñçl·',
      'aaaaaeeeeiiiiooooouuuuncl'),
    '[^a-z0-9]+', '-', 'g'));
$$;

-- Código único a partir del nombre (quitando S.L., S.A., etc.)
create or replace function portal_new_referral_code(cname text, cid uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  base text := left(portal_slug(regexp_replace(coalesce(cname, ''), '\m(s\.?l\.?u?|s\.?a\.?|s\.?c\.?p\.?|sccl|llc)\M\.?', '', 'gi')), 30);
  code text;
  n int := 1;
begin
  if base = '' then base := 'cliente'; end if;
  code := base;
  while exists (select 1 from clients where referral_code = code and id <> cid) loop
    n := n + 1;
    code := base || '-' || n;
  end loop;
  return code;
end;
$$;

create or replace function trg_clients_referral_code()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.referral_code is null or new.referral_code = '' then
    new.referral_code := portal_new_referral_code(new.name, new.id);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_clients_referral_code on clients;
create trigger trg_clients_referral_code
  before insert or update on clients
  for each row execute function trg_clients_referral_code();

-- Rellena los clientes que ya existen (uno a uno, para no repetir códigos)
do $$
declare r record;
begin
  for r in select id, name from clients where referral_code is null or referral_code = '' order by created_at loop
    update clients set referral_code = portal_new_referral_code(r.name, r.id) where id = r.id;
  end loop;
end $$;

create unique index if not exists clients_referral_code_key on clients (referral_code);

-- Clientes que entran por Ana: sin portal. Revisar en el SQL Editor después
-- (select name, portal_off from clients order by name) y corregir a mano.
update clients set portal_off = true
where portal_off = false
  and (name ilike '%arqteria%' or name ilike '%pineda%' or name ilike '%am reformas%');

-- Siguiente paso PARA EL CLIENTE (el next_step de siempre es interno)
alter table projects add column if not exists client_next_step text;
-- "Ahora no" en el aviso de invitar al portal
alter table projects add column if not exists portal_prompt_dismissed boolean not null default false;

-- Documentos que ve el cliente (por defecto, ninguno)
alter table files add column if not exists client_visible boolean not null default false;

-- El equipo (admin y director) marca o desmarca "visible para el cliente"
drop policy if exists "files_update_staff" on files;
create policy "files_update_staff" on files for update to authenticated
  using (is_staff()) with check (is_staff());

-- ---------------------------------------------------------------------------
-- 3. Lo que ve el cliente: una sola función, solo campos pensados para él
-- ---------------------------------------------------------------------------
-- Fases en las que el cliente ve el proyecto
create or replace function portal_visible_status(s text)
returns boolean
language sql
immutable
as $$
  select s in ('propuesta', 'presupuesto', 'desarrollo', 'testing', 'mantenimiento');
$$;

-- Empresa del usuario que llama, si es cliente
create or replace function portal_my_client()
returns uuid
language sql
security definer
set search_path = public
stable
as $$
  select client_id from profiles where id = auth.uid() and role = 'cliente';
$$;
grant execute on function portal_my_client() to authenticated;

-- p_client: solo para que admin/director vean el portal "como el cliente".
-- Un cliente siempre ve el suyo (se ignora p_client).
create or replace function portal_home(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := portal_my_client();
  preview boolean := false;
begin
  if cid is null then
    if p_client is null or not is_staff() then
      return null;
    end if;
    cid := p_client;
    preview := true;
  end if;

  if not preview then
    update profiles set portal_last_seen_at = now() where id = auth.uid();
  end if;

  return jsonb_build_object(
    'preview', preview,
    'me', (select full_name from profiles where id = auth.uid()),
    'client', (
      select jsonb_build_object('id', c.id, 'name', c.name, 'referral_code', c.referral_code, 'lang', c.portal_lang)
      from clients c where c.id = cid
    ),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'status', p.status,
        'next_step', nullif(trim(coalesce(p.client_next_step, '')), ''),
        'updated_at', p.updated_at,
        -- Equipo visible: dirección (Eloi) y responsable del proyecto. Los
        -- developers no salen.
        'team', coalesce((
          select jsonb_agg(jsonb_build_object('id', pr.id, 'name', pr.full_name, 'color', pr.color,
                   'lead', pr.id = p.owner_id) order by (pr.id = p.owner_id), pr.full_name)
          from profiles pr
          where pr.role in ('admin', 'director')
            and (pr.id = p.owner_id or pr.id in (select user_id from owners))
        ), '[]'::jsonb),
        'files', coalesce((
          select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.filename, 'type', f.content_type,
                   'size', f.size_bytes, 'at', f.uploaded_at) order by f.uploaded_at desc)
          from files f where f.project_id = p.id and f.client_visible
        ), '[]'::jsonb)
      ) order by p.created_at)
      from projects p
      where p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_home(uuid) from public, anon;
grant execute on function portal_home(uuid) to authenticated;

-- Ruta del archivo para descargarlo, solo si es visible para quien llama.
-- La URL firmada la genera el servidor después de esta comprobación.
create or replace function portal_file_path(fid uuid)
returns text
language sql
security definer
set search_path = public
stable
as $$
  select f.storage_path
  from files f join projects p on p.id = f.project_id
  where f.id = fid and f.client_visible and p.kind = 'cliente'
    and portal_visible_status(p.status)
    and (p.client_id = portal_my_client() or is_staff());
$$;
revoke all on function portal_file_path(uuid) from public, anon;
grant execute on function portal_file_path(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lo que ve el equipo (solo admin): quién tiene acceso y a quién invitar
-- ---------------------------------------------------------------------------
create or replace function portal_users(cid uuid)
returns table (id uuid, full_name text, email text, last_seen timestamptz, invited_at timestamptz)
language sql
security definer
set search_path = public
stable
as $$
  select pr.id, pr.full_name, u.email::text, pr.portal_last_seen_at, pr.created_at
  from profiles pr join auth.users u on u.id = pr.id
  where is_admin() and pr.role = 'cliente' and pr.client_id = cid
  order by pr.created_at;
$$;
revoke all on function portal_users(uuid) from public, anon;
grant execute on function portal_users(uuid) to authenticated;

-- Proyectos cuyo cliente aún no tiene acceso al portal (aviso con un clic)
create or replace function portal_pending_invites()
returns table (project_id uuid, project_name text, client_id uuid, client_name text, status text)
language sql
security definer
set search_path = public
stable
as $$
  select p.id, p.name, c.id, c.name, p.status
  from projects p join clients c on c.id = p.client_id
  where is_admin()
    and p.kind = 'cliente'
    and portal_visible_status(p.status)
    and not c.portal_off
    and not p.portal_prompt_dismissed
    and not exists (select 1 from profiles pr where pr.role = 'cliente' and pr.client_id = c.id)
  order by p.updated_at desc;
$$;
revoke all on function portal_pending_invites() from public, anon;
grant execute on function portal_pending_invites() to authenticated;

commit;

-- ============================================================================
-- Migración: ajustes del portal del cliente (tras la primera prueba, 6 nov)
--
--   1) "Tu equipo": salían todos los propietarios (también la cuenta de
--      Claudia). Ahora sale el responsable del proyecto + las personas
--      marcadas con profiles.portal_visible (Eloi).
--   2) Códigos de referidos: los acentos guardados como letra + tilde
--      separada daban "dpag-s". Ahora se quitan todos los acentos y se
--      regeneran los códigos (aún no se han compartido con nadie).
--
-- Ejecutar ANTES de publicar el código. Es idempotente.
-- ============================================================================

begin;

-- 1. Quién sale como "Dirección" en el portal
alter table profiles add column if not exists portal_visible boolean not null default false;
update profiles set portal_visible = true
where id in (select user_id from owners)
  and coalesce(full_name, '') not ilike 'claud%'
  and role = 'admin';

create or replace function portal_home(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := portal_my_client();
  preview boolean := false;
begin
  if cid is null then
    if p_client is null or not is_staff() then
      return null;
    end if;
    cid := p_client;
    preview := true;
  end if;

  if not preview then
    update profiles set portal_last_seen_at = now() where id = auth.uid();
  end if;

  return jsonb_build_object(
    'preview', preview,
    'me', (select full_name from profiles where id = auth.uid()),
    'client', (
      select jsonb_build_object('id', c.id, 'name', c.name, 'referral_code', c.referral_code, 'lang', c.portal_lang)
      from clients c where c.id = cid
    ),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'status', p.status,
        'next_step', nullif(trim(coalesce(p.client_next_step, '')), ''),
        'updated_at', p.updated_at,
        -- Equipo visible: responsable del proyecto + Dirección (portal_visible).
        -- Los developers no salen.
        'team', coalesce((
          select jsonb_agg(jsonb_build_object('id', pr.id, 'name', pr.full_name, 'color', pr.color,
                   'lead', pr.id = p.owner_id) order by (pr.id = p.owner_id), pr.full_name)
          from profiles pr
          where pr.role in ('admin', 'director')
            and (pr.id = p.owner_id or pr.portal_visible)
        ), '[]'::jsonb),
        'files', coalesce((
          select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.filename, 'type', f.content_type,
                   'size', f.size_bytes, 'at', f.uploaded_at) order by f.uploaded_at desc)
          from files f where f.project_id = p.id and f.client_visible
        ), '[]'::jsonb)
      ) order by p.created_at)
      from projects p
      where p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_home(uuid) from public, anon;
grant execute on function portal_home(uuid) to authenticated;

-- 2. Códigos sin acentos (NFD separa la letra del acento; se borra el acento)
create or replace function portal_slug(t text)
returns text
language sql
immutable
as $$
  select trim(both '-' from regexp_replace(
    regexp_replace(normalize(lower(replace(coalesce(t, ''), '·', '')), NFD), '[\u0300-\u036f]', '', 'g'),
    '[^a-z0-9]+', '-', 'g'));
$$;

alter table clients disable trigger trg_clients_referral_code;
update clients set referral_code = null;
alter table clients enable trigger trg_clients_referral_code;
do $$
declare r record;
begin
  for r in select id, name from clients order by created_at loop
    update clients set referral_code = portal_new_referral_code(r.name, r.id) where id = r.id;
  end loop;
end $$;

commit;


-- ===== supabase/migrations/2026-11-06c_portal_facturas.sql =====
-- ============================================================================
-- Migración: "Facturas y pagos" en el portal del cliente (6 nov 2026)
--
--   El cliente ve SUS facturas (número, concepto, fecha, importe emitido,
--   estado y el PDF), lo que tiene pendiente de pago y su cuota mensual activa.
--   Nunca ve: lo recibido real por el banco, comisiones, costes de dev,
--   márgenes, notas internas ni nada del resto de Finanzas.
--
--   - fin_invoices.portal_concept: concepto limpio para el cliente. El
--     concepto interno lleva a veces notas ("· recibido $… (wire, comisión…)").
--     Si está vacío, el portal usa el concepto interno cortado en " · ".
--   - Bucket privado "invoices": PDF de cada factura en "<client_id>/<número>.pdf".
--     Subir: propietarios. Leer: solo Finanzas (aal2). El cliente lo abre con
--     una URL temporal que firma el servidor tras comprobar que es suya.
--   - Cómo se sabe de quién es una factura: por el proyecto de Finanzas
--     enlazado a un proyecto del OPS de ese cliente o por el nombre
--     del cliente escrito en la factura.
--   - En "Ver como cliente", la parte de facturas solo la ven los propietarios.
--
-- Ejecutar ANTES de publicar el código. Es idempotente.
-- ============================================================================

begin;

alter table fin_invoices add column if not exists portal_concept text;

-- Conceptos limpios de las facturas que ya existen (las que llevan notas)
update fin_invoices
set portal_concept = trim(regexp_replace(split_part(concept, ' · ', 1), '\s*\(Stripe\)\s*$', ''))
where portal_concept is null
  and (concept like '% · %' or concept like '%(Stripe)%');

-- Bucket de PDFs de facturas
insert into storage.buckets (id, name, public)
values ('invoices', 'invoices', false)
on conflict (id) do nothing;

drop policy if exists "invoices_insert_owner" on storage.objects;
create policy "invoices_insert_owner" on storage.objects for insert to authenticated
  with check (bucket_id = 'invoices' and is_owner());
drop policy if exists "invoices_select_finance" on storage.objects;
create policy "invoices_select_finance" on storage.objects for select to authenticated
  using (bucket_id = 'invoices' and can_see_finance());
drop policy if exists "invoices_delete_finance" on storage.objects;
create policy "invoices_delete_finance" on storage.objects for delete to authenticated
  using (bucket_id = 'invoices' and can_see_finance());

-- ¿Es esta factura de este cliente?
create or replace function portal_invoice_of(i fin_invoices, cid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
      select 1 from fin_projects fp join projects p on p.id = fp.project_id
      where fp.id = i.fin_project_id and p.client_id = cid
    )
    or portal_slug(i.client) = (select portal_slug(c.name) from clients c where c.id = cid);
$$;
revoke all on function portal_invoice_of(fin_invoices, uuid) from public, anon, authenticated;

-- Facturas y pagos del cliente. p_client: vista previa (solo propietarios).
create or replace function portal_billing(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not is_owner() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return jsonb_build_object(
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id,
        'number', i.number,
        'concept', coalesce(nullif(trim(i.portal_concept), ''), trim(split_part(i.concept, ' · ', 1))),
        'date', i.date,
        'kind', i.kind,
        'status', i.status,
        'eur', i.eur,
        'usd', i.usd,
        'pdf', exists (
          select 1 from storage.objects o
          where o.bucket_id = 'invoices' and o.name = cid::text || '/' || i.number || '.pdf'
        )
      ) order by i.date desc, i.number desc)
      from fin_invoices i
      where portal_invoice_of(i, cid)
    ), '[]'::jsonb),
    'fees', coalesce((
      select jsonb_agg(jsonb_build_object('title', r.title, 'eur', r.client_eur_month) order by fp.position, r.slot)
      from fin_recurrences r
      join fin_projects fp on fp.id = r.fin_project_id
      left join projects p on p.id = fp.project_id
      where r.active and r.client_eur_month > 0
        and (p.client_id = cid
             or (fp.project_id is null
                 and portal_slug(fp.name) like (select portal_slug(c.name) from clients c where c.id = cid) || '%'))
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_billing(uuid) from public, anon;
grant execute on function portal_billing(uuid) to authenticated;

-- Ruta del PDF de una factura, solo si es del cliente que la pide (o propietario)
create or replace function portal_invoice_path(iid uuid)
returns text
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
  i fin_invoices;
  c record;
begin
  select * into i from fin_invoices where id = iid;
  if i.id is null then return null; end if;
  for c in select id from clients where not portal_off and (id = cid or (cid is null and is_owner())) loop
    if portal_invoice_of(i, c.id) then
      return c.id::text || '/' || i.number || '.pdf';
    end if;
  end loop;
  return null;
end;
$$;
revoke all on function portal_invoice_path(uuid) from public, anon;
grant execute on function portal_invoice_path(uuid) to authenticated;

commit;



-- ===== supabase/migrations/2026-11-06d_portal_cuota.sql =====
-- ============================================================================
-- Migración: portal del cliente, cuota mensual = solo el tramo en curso (6 nov)
--   dPagès tiene activos los dos tramos (350 meses 1-6 y 150 desde el 7) y el
--   portal enseñaba los dos. Ahora sale solo el primero activo de cada proyecto.
--   OJO: en abril 2027 hay que desactivar el tramo 1 de dPagès en Finanzas.
-- ============================================================================

begin;

-- Facturas y pagos del cliente. p_client: vista previa (solo propietarios).
create or replace function portal_billing(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not is_owner() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return jsonb_build_object(
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id,
        'number', i.number,
        'concept', coalesce(nullif(trim(i.portal_concept), ''), trim(split_part(i.concept, ' · ', 1))),
        'date', i.date,
        'kind', i.kind,
        'status', i.status,
        'eur', i.eur,
        'usd', i.usd,
        'pdf', exists (
          select 1 from storage.objects o
          where o.bucket_id = 'invoices' and o.name = cid::text || '/' || i.number || '.pdf'
        )
      ) order by i.date desc, i.number desc)
      from fin_invoices i
      where portal_invoice_of(i, cid)
    ), '[]'::jsonb),
    'fees', coalesce((
      -- Solo el tramo en curso de cada proyecto (el primero activo): dPagès
      -- tiene activos los dos (meses 1-6 y mes 7+) y no se deben sumar.
      select jsonb_agg(jsonb_build_object('title', r.title, 'eur', r.client_eur_month) order by fp.position)
      from (
        select distinct on (fin_project_id) * from fin_recurrences
        where active and client_eur_month > 0
        order by fin_project_id, slot
      ) r
      join fin_projects fp on fp.id = r.fin_project_id
      left join projects p on p.id = fp.project_id
      where r.active and r.client_eur_month > 0
        and (p.client_id = cid
             or (fp.project_id is null
                 and portal_slug(fp.name) like (select portal_slug(c.name) from clients c where c.id = cid) || '%'))
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_billing(uuid) from public, anon;
grant execute on function portal_billing(uuid) to authenticated;

commit;


-- 2026-11-09: estado Parado para clientes
-- Estado "Parado" para clientes: hubo oportunidad, pero se paró o no salió
-- (distinto de "Ex cliente", que es quien fue cliente y ya no lo es).
alter table clients drop constraint if exists clients_status_check;
alter table clients add constraint clients_status_check
  check (status in ('lead', 'prospect', 'client', 'paused', 'former'));

-- Mònica Guilera y AM Reformas nunca llegaron a ser clientes: pasan a Parado
update clients set status = 'paused' where name in ('Mònica Guilera', 'AM Reformas');


-- ===== supabase/migrations/2026-11-11_stripe_pdf_portal.sql =====
-- ============================================================================
-- Migración: facturas de Stripe en el portal del cliente (11 nov)
--   1. Una factura es del cliente también si su nombre EMPIEZA por el del cliente
--      ("Steknos F2" → Steknos), igual que ya pasaba con las cuotas.
--   2. stripe_invoice_client: a qué cliente va el PDF de una factura de Stripe.
--      Solo lo usa el webhook (con service_role) para guardar el PDF en
--      invoices/<cliente>/<número>.pdf.
-- ============================================================================

begin;

create or replace function portal_invoice_of(i fin_invoices, cid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
      select 1 from fin_projects fp join projects p on p.id = fp.project_id
      where fp.id = i.fin_project_id and p.client_id = cid
    )
    or portal_slug(i.client) like (select portal_slug(c.name) from clients c where c.id = cid) || '%';
$$;
revoke all on function portal_invoice_of(fin_invoices, uuid) from public, anon, authenticated;

create or replace function stripe_invoice_client(p_stripe_id text)
returns table (client_id uuid, number text)
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  i fin_invoices;
begin
  select * into i from fin_invoices where stripe_invoice_id = p_stripe_id;
  if i.id is null then return; end if;
  return query
    select c.id, i.number from clients c
    where portal_invoice_of(i, c.id)
    order by length(c.name) desc
    limit 1;
end;
$$;
revoke all on function stripe_invoice_client(text) from public, anon, authenticated;
grant execute on function stripe_invoice_client(text) to service_role;

commit;


-- ===== supabase/migrations/2026-11-12_seguridad_portal.sql =====
-- ============================================================================
-- Migración: seguridad del portal y de los devs (12 nov 2026)
--   1. Facturas y cuotas del portal: el cliente se decide por un client_id
--      guardado (factura y proyecto de Finanzas), NUNCA por el nombre.
--   2. Archivos: un dev solo sube archivos a su proyecto, a nombre suyo, en la
--      carpeta de ese proyecto y sin poder hacerlos visibles al cliente.
--   3. Clientes: un dev solo ve los clientes de sus proyectos.
--   4. Facturas de cualquier cliente (vista previa del portal, PDFs): exigen
--      propietario + verificación en dos pasos (can_see_finance), no solo
--      propietario.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1) client_id en Finanzas
-- ---------------------------------------------------------------------------
alter table fin_projects add column if not exists client_id uuid references clients (id) on delete set null;
alter table fin_invoices add column if not exists client_id uuid references clients (id) on delete set null;
create index if not exists fin_invoices_client_id_idx on fin_invoices (client_id);

-- Cliente "inequívoco" a partir de un nombre: solo si el nombre normalizado
-- coincide EXACTO con un único cliente (y tiene al menos 3 letras).
create or replace function fin_client_by_exact_name(p_name text)
returns uuid
language sql
security definer
set search_path = public
stable
as $$
  select case when count(*) = 1 then (array_agg(c.id))[1] end
  from clients c
  where length(portal_slug(p_name)) >= 3
    and portal_slug(c.name) = portal_slug(p_name);
$$;
revoke all on function fin_client_by_exact_name(text) from public, anon, authenticated;

-- Relleno inicial (una sola vez). Proyectos de Finanzas: por el proyecto del
-- OPS; si no tiene, por el nombre (aquí sí por prefijo, el más largo, porque
-- "Steknos F2" o "Saher — ROMA" son de Steknos y Saher). Revisar el resultado:
--   select fp.name, c.name from fin_projects fp left join clients c on c.id = fp.client_id;
update fin_projects fp set client_id = p.client_id
from projects p
where p.id = fp.project_id and fp.client_id is null and p.client_id is not null;

update fin_projects fp set client_id = (
  select c.id from clients c
  where length(portal_slug(c.name)) >= 3
    and portal_slug(fp.name) like portal_slug(c.name) || '%'
  order by length(portal_slug(c.name)) desc
  limit 1)
where fp.client_id is null;

-- Facturas: por su proyecto de Finanzas; si no tiene, por el nombre (igual).
update fin_invoices i set client_id = fp.client_id
from fin_projects fp
where fp.id = i.fin_project_id and i.client_id is null and fp.client_id is not null;

update fin_invoices i set client_id = (
  select c.id from clients c
  where length(portal_slug(c.name)) >= 3
    and portal_slug(i.client) like portal_slug(c.name) || '%'
  order by length(portal_slug(c.name)) desc
  limit 1)
where i.client_id is null;

-- A partir de ahora, automático y sin prefijos:
--   proyecto de Finanzas → cliente de su proyecto del OPS, o nombre exacto
--   factura → cliente de su proyecto de Finanzas, o nombre exacto
-- (se puede poner a mano en cualquier momento; si ya tiene, no se toca)
create or replace function trg_fin_projects_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.client_id is null and new.project_id is not null then
    select client_id into new.client_id from projects where id = new.project_id;
  end if;
  if new.client_id is null then
    new.client_id := fin_client_by_exact_name(new.name);
  end if;
  return new;
end;
$$;
drop trigger if exists fin_projects_client on fin_projects;
create trigger fin_projects_client before insert or update of project_id, name, client_id on fin_projects
  for each row execute function trg_fin_projects_client();

create or replace function trg_fin_invoices_client()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.client_id is null and new.fin_project_id is not null then
    select client_id into new.client_id from fin_projects where id = new.fin_project_id;
  end if;
  if new.client_id is null then
    new.client_id := fin_client_by_exact_name(new.client);
  end if;
  return new;
end;
$$;
drop trigger if exists fin_invoices_client on fin_invoices;
create trigger fin_invoices_client before insert or update of fin_project_id, client, client_id on fin_invoices
  for each row execute function trg_fin_invoices_client();

-- ¿Es esta factura de este cliente? Solo por client_id.
create or replace function portal_invoice_of(i fin_invoices, cid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select cid is not null and i.client_id = cid;
$$;
revoke all on function portal_invoice_of(fin_invoices, uuid) from public, anon, authenticated;

-- PDF de una factura de Stripe: a la carpeta de SU cliente (por client_id)
create or replace function stripe_invoice_client(p_stripe_id text)
returns table (client_id uuid, number text)
language sql
security definer
set search_path = public
stable
as $$
  select i.client_id, i.number from fin_invoices i
  where i.stripe_invoice_id = p_stripe_id and i.client_id is not null
  limit 1;
$$;
revoke all on function stripe_invoice_client(text) from public, anon, authenticated;
grant execute on function stripe_invoice_client(text) to service_role;

-- Facturas y cuotas del cliente. p_client: vista previa (propietario + 2 pasos)
create or replace function portal_billing(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not can_see_finance() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return jsonb_build_object(
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id,
        'number', i.number,
        'concept', coalesce(nullif(trim(i.portal_concept), ''), trim(split_part(i.concept, ' · ', 1))),
        'date', i.date,
        'kind', i.kind,
        'status', i.status,
        'eur', i.eur,
        'usd', i.usd,
        'pdf', exists (
          select 1 from storage.objects o
          where o.bucket_id = 'invoices' and o.name = cid::text || '/' || i.number || '.pdf'
        )
      ) order by i.date desc, i.number desc)
      from fin_invoices i
      where i.client_id = cid
    ), '[]'::jsonb),
    'fees', coalesce((
      -- Solo el tramo en curso de cada proyecto (el primero activo)
      select jsonb_agg(jsonb_build_object('title', r.title, 'eur', r.client_eur_month) order by fp.position)
      from (
        select distinct on (fin_project_id) * from fin_recurrences
        where active and client_eur_month > 0
        order by fin_project_id, slot
      ) r
      join fin_projects fp on fp.id = r.fin_project_id
      where fp.client_id = cid
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_billing(uuid) from public, anon;
grant execute on function portal_billing(uuid) to authenticated;

-- Ruta del PDF de una factura: el cliente, la suya; vista previa, propietario + 2 pasos
create or replace function portal_invoice_path(iid uuid)
returns text
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
  i fin_invoices;
begin
  select * into i from fin_invoices where id = iid;
  if i.id is null or i.client_id is null then return null; end if;
  if cid is null and not can_see_finance() then return null; end if;
  if cid is not null and i.client_id <> cid then return null; end if;
  if exists (select 1 from clients where id = i.client_id and portal_off) then return null; end if;
  return i.client_id::text || '/' || i.number || '.pdf';
end;
$$;
revoke all on function portal_invoice_path(uuid) from public, anon;
grant execute on function portal_invoice_path(uuid) to authenticated;

-- Subir PDFs de facturas: propietario + 2 pasos (el webhook usa service_role)
drop policy if exists "invoices_insert_owner" on storage.objects;
create policy "invoices_insert_owner" on storage.objects for insert to authenticated
  with check (bucket_id = 'invoices' and can_see_finance());

-- ---------------------------------------------------------------------------
-- 2) Archivos
-- ---------------------------------------------------------------------------
-- Dev: solo en su proyecto, a su nombre (staff puede subir por otro), en la carpeta del proyecto y nunca
-- visible al cliente (eso lo decide el staff con files_update_staff).
drop policy if exists "files_insert_member" on files;
create policy "files_insert_member" on files for insert to authenticated with check (
  is_project_member(project_id)
  and (uploaded_by = auth.uid() or is_staff())
  and storage_path like project_id::text || '/%'
  and (coalesce(client_visible, false) = false or is_staff())
);

-- El portal solo sirve archivos que están en la carpeta de su propio proyecto
create or replace function portal_file_path(fid uuid)
returns text
language sql
security definer
set search_path = public
stable
as $$
  select f.storage_path
  from files f join projects p on p.id = f.project_id
  where f.id = fid and f.client_visible and p.kind = 'cliente'
    and portal_visible_status(p.status)
    and f.storage_path like p.id::text || '/%'
    and (p.client_id = portal_my_client() or is_staff());
$$;
revoke all on function portal_file_path(uuid) from public, anon;
grant execute on function portal_file_path(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 3) Clientes: staff todos; dev solo los de sus proyectos
-- ---------------------------------------------------------------------------
drop policy if exists "clients_select" on clients;
create policy "clients_select" on clients for select to authenticated using (
  is_staff()
  or (is_team() and exists (
    select 1 from projects p where p.client_id = clients.id and is_project_member(p.id)))
);

commit;

-- Comprobación después de ejecutar (debe salir cada proyecto/factura con su cliente):
--   select fp.name, c.name as cliente from fin_projects fp left join clients c on c.id = fp.client_id order by 1;
--   select i.number, i.client, c.name as cliente from fin_invoices i left join clients c on c.id = i.client_id order by i.date desc;


-- ===== supabase/migrations/2026-11-12b_seguridad_media.sql =====
-- ============================================================================
-- Migración: seguridad, segunda tanda (12 nov 2026)
--   1. Nadie puede escribir a nombre de otro: actualizaciones, tareas, ideas
--      (al crear) y, al editar, el autor no se puede cambiar (salvo admin).
--   2. Enlaces del proyecto: los edita quien los creó o el staff.
--   3. Borrar tareas/archivos propios exige seguir en el proyecto.
--   4. Perfil propio: no se puede cambiar portal_visible ni added_by.
--   5. portal_new_referral_code: fuera del alcance de la API (solo lo usa
--      el trigger de clientes).
-- ============================================================================

begin;

-- 1) Autoría al crear
drop policy if exists "notes_insert_member" on notes;
create policy "notes_insert_member" on notes for insert to authenticated
  with check (is_project_member(project_id) and author_id = auth.uid());

drop policy if exists "tasks_insert_member" on tasks;
create policy "tasks_insert_member" on tasks for insert to authenticated
  with check (is_project_member(project_id) and created_by = auth.uid());

drop policy if exists "ideas_insert_member" on content_ideas;
create policy "ideas_insert_member" on content_ideas for insert to authenticated
  with check (is_project_member(project_id) and created_by = auth.uid());

-- 1b) Autoría al editar: la columna de autor no cambia (salvo admin)
create or replace function trg_keep_author()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  col text := tg_argv[0];
begin
  if (to_jsonb(new) ->> col) is distinct from (to_jsonb(old) ->> col) and not is_admin() then
    raise exception 'No se puede cambiar el autor (%)', col using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists keep_author on notes;
create trigger keep_author before update on notes for each row execute function trg_keep_author('author_id');
drop trigger if exists keep_author on tasks;
create trigger keep_author before update on tasks for each row execute function trg_keep_author('created_by');
drop trigger if exists keep_author on files;
create trigger keep_author before update on files for each row execute function trg_keep_author('uploaded_by');
drop trigger if exists keep_author on project_links;
create trigger keep_author before update on project_links for each row execute function trg_keep_author('created_by');
drop trigger if exists keep_author on content_ideas;
create trigger keep_author before update on content_ideas for each row execute function trg_keep_author('created_by');
drop trigger if exists keep_author on task_comments;
create trigger keep_author before update on task_comments for each row execute function trg_keep_author('author_id');

-- 2) Enlaces: editar solo quien lo creó o el staff
drop policy if exists "links_update_member" on project_links;
create policy "links_update_member" on project_links for update to authenticated
  using (is_project_member(project_id) and (is_staff() or created_by = auth.uid()))
  with check (is_project_member(project_id) and (is_staff() or created_by = auth.uid()));

-- 3) Borrar lo propio solo mientras sigues en el proyecto
drop policy if exists "tasks_delete_owner" on tasks;
create policy "tasks_delete_owner" on tasks for delete to authenticated
  using (is_staff() or (is_project_member(project_id) and created_by = auth.uid()));

drop policy if exists "files_delete_owner" on files;
create policy "files_delete_owner" on files for delete to authenticated
  using (is_staff() or (is_project_member(project_id) and uploaded_by = auth.uid()));

-- 4) Perfil propio: portal_visible y added_by solo los cambia un admin
create or replace function trg_profiles_protect_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not is_admin() and (
       new.portal_visible is distinct from old.portal_visible
    or new.added_by is distinct from old.added_by) then
    raise exception 'Solo un administrador puede cambiar estos datos del perfil' using errcode = '42501';
  end if;
  return new;
end;
$$;
drop trigger if exists profiles_protect_fields on profiles;
create trigger profiles_protect_fields before update on profiles
  for each row execute function trg_profiles_protect_fields();

-- 5) Generador de códigos de referido: solo para el trigger (security definer)
revoke all on function portal_new_referral_code(text, uuid) from public, anon, authenticated;

commit;

-- ===========================================================================
-- Portal por proyecto (ver migrations/2026-11-12c_portal_por_proyecto.sql)
-- ===========================================================================

create or replace function portal_billing(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not can_see_finance() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return jsonb_build_object(
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', i.id,
        'number', i.number,
        'concept', coalesce(nullif(trim(i.portal_concept), ''), trim(split_part(i.concept, ' · ', 1))),
        'date', i.date,
        'kind', i.kind,
        'status', i.status,
        'eur', i.eur,
        'usd', i.usd,
        'project_id', fp.project_id,
        'pdf', exists (
          select 1 from storage.objects o
          where o.bucket_id = 'invoices' and o.name = cid::text || '/' || i.number || '.pdf'
        )
      ) order by i.date desc, i.number desc)
      from fin_invoices i
      left join fin_projects fp on fp.id = i.fin_project_id
      where i.client_id = cid
    ), '[]'::jsonb),
    'fees', coalesce((
      select jsonb_agg(jsonb_build_object('title', r.title, 'eur', r.client_eur_month, 'project_id', fp.project_id) order by fp.position)
      from (
        select distinct on (fin_project_id) * from fin_recurrences
        where active and client_eur_month > 0
        order by fin_project_id, slot
      ) r
      join fin_projects fp on fp.id = r.fin_project_id
      where fp.client_id = cid
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_billing(uuid) from public, anon;
grant execute on function portal_billing(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- Peticiones del cliente (migración 2026-11-30_peticiones.sql)
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- 1. Tabla
-- ---------------------------------------------------------------------------
create table if not exists requests (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references projects (id) on delete cascade,
  -- Se rellena solo a partir del proyecto (trigger). Sirve para el portal.
  client_id uuid references clients (id) on delete set null,
  text text not null check (length(trim(text)) between 1 and 4000),
  urgent boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'in_progress', 'done')),
  -- Lo marca el equipo. El cliente nunca lo recibe.
  out_of_scope boolean not null default false,
  -- Lo que sí ve el cliente (p. ej. "Fora del que es va signar. Ho valorem a part.")
  client_note text check (client_note is null or length(client_note) <= 2000),
  via text not null default 'portal' check (via in ('portal', 'correo', 'whatsapp', 'reunion')),
  requested_by text check (requested_by is null or length(requested_by) <= 200),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null default auth.uid(),
  updated_at timestamptz not null default now(),
  -- Primera vez que alguien del equipo la vio (null = "nueva")
  seen_at timestamptz
);
create index if not exists requests_project_idx on requests (project_id, created_at desc);
create index if not exists requests_client_idx on requests (client_id);
create index if not exists requests_unseen_idx on requests (project_id) where seen_at is null;

-- client_id siempre el del proyecto; updated_at solo si cambia algo que no sea seen_at
create or replace function trg_requests_before()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' or new.project_id is distinct from old.project_id then
    select client_id into new.client_id from projects where id = new.project_id;
  else
    new.client_id := old.client_id;
  end if;
  if tg_op = 'INSERT' then
    -- Quien la crea es quien está conectado (no se puede poner a nombre de otro)
    if auth.uid() is not null then
      new.created_by := auth.uid();
    end if;
    new.created_at := now();
    new.updated_at := now();
  else
    new.created_at := old.created_at;
    new.created_by := old.created_by;
    if (new.text, new.urgent, new.status, new.out_of_scope, new.client_note, new.via, new.requested_by, new.project_id)
       is distinct from
       (old.text, old.urgent, old.status, old.out_of_scope, old.client_note, old.via, old.requested_by, old.project_id) then
      new.updated_at := now();
    else
      new.updated_at := old.updated_at;
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function trg_requests_before() from public, authenticated, anon;

drop trigger if exists trg_requests_before on requests;
create trigger trg_requests_before
  before insert or update on requests
  for each row execute function trg_requests_before();

-- ---------------------------------------------------------------------------
-- 2. Permisos del equipo
-- ---------------------------------------------------------------------------
alter table requests enable row level security;

drop policy if exists "requests_select_member" on requests;
drop policy if exists "requests_insert_staff" on requests;
drop policy if exists "requests_update_staff" on requests;
drop policy if exists "requests_delete_staff" on requests;

-- is_project_member ya incluye a admin/director y excluye comercial y cliente
create policy "requests_select_member" on requests for select to authenticated
  using (is_project_member(project_id));
-- Lo que entra desde el portal solo lo crea portal_request_create()
create policy "requests_insert_staff" on requests for insert to authenticated
  with check (is_staff() and via <> 'portal');
create policy "requests_update_staff" on requests for update to authenticated
  using (is_staff()) with check (is_staff());
-- Solo para corregir errores (algo pasado dos veces, en el proyecto equivocado…)
create policy "requests_delete_staff" on requests for delete to authenticated
  using (is_staff());

-- Avisos en vivo en el OPS (contador del menú y tablas)
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'requests') then
    alter publication supabase_realtime add table requests;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Portal del cliente
-- ---------------------------------------------------------------------------
-- Peticiones de los proyectos que el cliente ve en su portal. NUNCA devuelve
-- out_of_scope, created_by ni seen_at.
create or replace function portal_requests(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not is_staff() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id,
      'project_id', r.project_id,
      'text', r.text,
      'urgent', r.urgent,
      'status', r.status,
      'note', nullif(trim(coalesce(r.client_note, '')), ''),
      'via', r.via,
      'by', r.requested_by,
      'at', r.created_at
    ) order by r.created_at desc)
    from requests r
    join projects p on p.id = r.project_id
    where p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
  ), '[]'::jsonb);
end;
$$;
revoke all on function portal_requests(uuid) from public, anon;
grant execute on function portal_requests(uuid) to authenticated;

-- El cliente pide un cambio en uno de SUS proyectos. Solo el cliente (la
-- vista previa del equipo no crea). Devuelve la fila en el mismo formato que
-- portal_requests().
create or replace function portal_request_create(p_project uuid, p_text text, p_urgent boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := portal_my_client();
  t text := trim(coalesce(p_text, ''));
  who text;
  r requests;
begin
  if cid is null then
    raise exception 'Només el client pot enviar peticions';
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    raise exception 'Portal no disponible';
  end if;
  if not exists (
    select 1 from projects p
    where p.id = p_project and p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
  ) then
    raise exception 'Projecte no trobat';
  end if;
  if length(t) = 0 then
    raise exception 'La petició és buida';
  end if;
  if length(t) > 4000 then
    raise exception 'La petició és massa llarga';
  end if;
  -- Freno contra envíos en bucle (un formulario normal no llega ni de lejos)
  if (select count(*) from requests where created_by = auth.uid() and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Massa peticions en poc temps. Torneu-ho a provar d''aquí a una estona.';
  end if;

  select coalesce(nullif(trim(pr.full_name), ''), split_part(u.email::text, '@', 1))
    into who
  from profiles pr join auth.users u on u.id = pr.id
  where pr.id = auth.uid();

  insert into requests (project_id, text, urgent, via, requested_by, created_by)
  values (p_project, t, coalesce(p_urgent, false), 'portal', who, auth.uid())
  returning * into r;

  return jsonb_build_object(
    'id', r.id,
    'project_id', r.project_id,
    'text', r.text,
    'urgent', r.urgent,
    'status', r.status,
    'note', null,
    'via', r.via,
    'by', r.requested_by,
    'at', r.created_at
  );
end;
$$;
revoke all on function portal_request_create(uuid, text, boolean) from public, anon;
grant execute on function portal_request_create(uuid, text, boolean) to authenticated;


-- ============================================================================
-- Migración: adjuntos en las peticiones + enlace al sistema (30 nov 2026)
--   1. Una petición puede llevar hasta 5 archivos (capturas, PDF, vídeos
--      cortos…). Se guardan en el bucket privado `request-files`, en
--      <project_id>/<carpeta>/<archivo>.
--      - El cliente sube a sus proyectos visibles y los enlaza al enviar la
--        petición (portal_request_create comprueba que son suyos).
--      - El equipo (admin y director) sube al pasar una petición.
--      - Los ven: el equipo del proyecto y el cliente de ese proyecto.
--   2. projects.client_app_url: la dirección del sistema que usa el cliente
--      (p. ej. https://saher.integralyaisolutions.com). El portal enseña un
--      botón «Obrir el sistema». Solo https.
-- Va ANTES del push. Se puede ejecutar más de una vez.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Enlace al sistema del cliente
-- ---------------------------------------------------------------------------
alter table projects add column if not exists client_app_url text;
alter table projects drop constraint if exists projects_client_app_url_https;
alter table projects add constraint projects_client_app_url_https
  check (client_app_url is null or client_app_url ~* '^https://[a-z0-9.-]+(:[0-9]+)?(/\S*)?$');

-- ---------------------------------------------------------------------------
-- 2. Archivos de las peticiones
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'request-files', 'request-files', false, 26214400,
  array[
    'image/png', 'image/jpeg', 'image/gif', 'image/webp', 'image/heic', 'image/heif',
    'application/pdf',
    'video/mp4', 'video/quicktime', 'video/webm',
    'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'audio/ogg', 'audio/webm', 'audio/wav',
    'text/plain', 'text/csv',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'application/vnd.ms-powerpoint',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'application/zip'
  ]
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Proyecto de una ruta del bucket (primera carpeta). null si no es un uuid.
create or replace function request_file_project(path text)
returns uuid
language plpgsql
immutable
as $$
begin
  return split_part(path, '/', 1)::uuid;
exception when others then
  return null;
end;
$$;

-- ¿Es un proyecto del cliente conectado y lo ve en su portal?
create or replace function portal_owns_project(pid uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1 from projects p
    join clients c on c.id = p.client_id
    where p.id = pid
      and p.client_id = portal_my_client()
      and p.kind = 'cliente'
      and portal_visible_status(p.status)
      and not coalesce(c.portal_off, false)
  );
$$;
revoke all on function portal_owns_project(uuid) from public, anon;
grant execute on function portal_owns_project(uuid) to authenticated;

drop policy if exists "request_files_obj_select" on storage.objects;
create policy "request_files_obj_select" on storage.objects for select to authenticated
  using (
    bucket_id = 'request-files'
    and (is_project_member(request_file_project(name)) or portal_owns_project(request_file_project(name)))
  );
-- ¿Puede quien está conectado subir a esta ruta? Equipo (admin y director)
-- en cualquier proyecto; el cliente, en sus proyectos visibles.
create or replace function request_file_can_upload(p_path text)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select request_file_project(p_path) is not null and (
    (is_staff() and exists (select 1 from projects pj where pj.id = request_file_project(p_path)))
    or portal_owns_project(request_file_project(p_path))
  );
$$;
revoke all on function request_file_can_upload(text) from public, anon;
grant execute on function request_file_can_upload(text) to authenticated;

drop policy if exists "request_files_obj_insert" on storage.objects;
create policy "request_files_obj_insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'request-files' and request_file_can_upload(name));

create table if not exists request_files (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references requests(id) on delete cascade,
  project_id uuid not null references projects(id) on delete cascade,
  storage_path text not null unique,
  filename text not null check (length(filename) between 1 and 200),
  content_type text,
  size_bytes bigint,
  uploaded_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists request_files_request_idx on request_files (request_id);
create index if not exists request_files_project_idx on request_files (project_id);

-- ¿Ya está enlazado a una petición? (security definer: el cliente no lee la tabla)
create or replace function request_file_attached(p_path text)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (select 1 from request_files rf where rf.storage_path = p_path);
$$;
revoke all on function request_file_attached(text) from public, anon;
grant execute on function request_file_attached(text) to authenticated;

-- Borrar del bucket: el equipo, o quien lo subió mientras aún no está en
-- ninguna petición (quitar un adjunto antes de enviar).
drop policy if exists "request_files_obj_delete" on storage.objects;
create policy "request_files_obj_delete" on storage.objects for delete to authenticated
  using (
    bucket_id = 'request-files'
    and (is_staff() or (owner_id = auth.uid()::text and not request_file_attached(name)))
  );

-- El proyecto sale siempre de la petición, y la ruta tiene que ser de ese proyecto
create or replace function trg_request_files_before()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  select project_id into new.project_id from requests where id = new.request_id;
  if new.project_id is null or request_file_project(new.storage_path) is distinct from new.project_id then
    raise exception 'El archivo no es de este proyecto';
  end if;
  new.uploaded_by := coalesce(auth.uid(), new.uploaded_by);
  new.created_at := now();
  return new;
end;
$$;
drop trigger if exists trg_request_files_before on request_files;
create trigger trg_request_files_before
  before insert on request_files
  for each row execute function trg_request_files_before();

alter table request_files enable row level security;
drop policy if exists "request_files_select_member" on request_files;
create policy "request_files_select_member" on request_files for select to authenticated
  using (is_project_member(project_id));
drop policy if exists "request_files_insert_staff" on request_files;
create policy "request_files_insert_staff" on request_files for insert to authenticated
  with check (is_staff());
drop policy if exists "request_files_delete_staff" on request_files;
create policy "request_files_delete_staff" on request_files for delete to authenticated
  using (is_staff());

do $$
begin
  alter publication supabase_realtime add table request_files;
exception when duplicate_object or undefined_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Portal: peticiones con sus archivos
-- ---------------------------------------------------------------------------
create or replace function portal_request_json(r requests)
returns jsonb
language sql
security definer
set search_path = public
stable
as $$
  select jsonb_build_object(
    'id', r.id,
    'project_id', r.project_id,
    'text', r.text,
    'urgent', r.urgent,
    'status', r.status,
    'note', nullif(trim(coalesce(r.client_note, '')), ''),
    'via', r.via,
    'by', r.requested_by,
    'at', r.created_at,
    'files', coalesce((
      select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.filename, 'type', f.content_type,
               'size', f.size_bytes, 'path', f.storage_path) order by f.created_at)
      from request_files f where f.request_id = r.id
    ), '[]'::jsonb)
  );
$$;
revoke all on function portal_request_json(requests) from public, anon, authenticated;

create or replace function portal_requests(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $$
declare
  cid uuid := portal_my_client();
begin
  if cid is null then
    if p_client is null or not is_staff() then
      return null;
    end if;
    cid := p_client;
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    return null;
  end if;

  return coalesce((
    select jsonb_agg(portal_request_json(r) order by r.created_at desc)
    from requests r
    join projects p on p.id = r.project_id
    where p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
  ), '[]'::jsonb);
end;
$$;
revoke all on function portal_requests(uuid) from public, anon;
grant execute on function portal_requests(uuid) to authenticated;

-- Antes tenía 3 parámetros; ahora acepta también los archivos ya subidos.
drop function if exists portal_request_create(uuid, text, boolean);
create or replace function portal_request_create(
  p_project uuid,
  p_text text,
  p_urgent boolean default false,
  p_files jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := portal_my_client();
  t text := trim(coalesce(p_text, ''));
  files jsonb := coalesce(p_files, '[]'::jsonb);
  who text;
  r requests;
  f jsonb;
  fpath text;
  fname text;
  obj record;
begin
  if cid is null then
    raise exception 'Només el client pot enviar peticions';
  end if;
  if exists (select 1 from clients where id = cid and portal_off) then
    raise exception 'Portal no disponible';
  end if;
  if not exists (
    select 1 from projects p
    where p.id = p_project and p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
  ) then
    raise exception 'Projecte no trobat';
  end if;
  if length(t) = 0 then
    raise exception 'La petició és buida';
  end if;
  if length(t) > 4000 then
    raise exception 'La petició és massa llarga';
  end if;
  if jsonb_typeof(files) <> 'array' or jsonb_array_length(files) > 5 then
    raise exception 'Màxim 5 arxius per petició';
  end if;
  -- Freno contra envíos en bucle (un formulario normal no llega ni de lejos)
  if (select count(*) from requests where created_by = auth.uid() and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'Massa peticions en poc temps. Torneu-ho a provar d''aquí a una estona.';
  end if;

  select coalesce(nullif(trim(pr.full_name), ''), split_part(u.email::text, '@', 1))
    into who
  from profiles pr join auth.users u on u.id = pr.id
  where pr.id = auth.uid();

  insert into requests (project_id, text, urgent, via, requested_by, created_by)
  values (p_project, t, coalesce(p_urgent, false), 'portal', who, auth.uid())
  returning * into r;

  -- Cada archivo: subido por esta persona, en este proyecto y aún sin petición
  for f in select * from jsonb_array_elements(files) loop
    fpath := f->>'path';
    if fpath is null or request_file_project(fpath) is distinct from p_project then
      raise exception 'Arxiu no vàlid';
    end if;
    select o.name, o.metadata into obj
    from storage.objects o
    where o.bucket_id = 'request-files' and o.name = fpath and o.owner_id = auth.uid()::text;
    if not found or exists (select 1 from request_files where storage_path = fpath) then
      raise exception 'Arxiu no vàlid';
    end if;
    fname := left(coalesce(nullif(trim(f->>'name'), ''), regexp_replace(fpath, '^.*/', '')), 200);
    insert into request_files (request_id, project_id, storage_path, filename, content_type, size_bytes)
    values (r.id, p_project, fpath, fname, obj.metadata->>'mimetype', nullif(obj.metadata->>'size', '')::bigint);
  end loop;

  return portal_request_json(r);
end;
$$;
revoke all on function portal_request_create(uuid, text, boolean, jsonb) from public, anon;
grant execute on function portal_request_create(uuid, text, boolean, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. portal_home: igual que antes + app_url de cada proyecto
-- ---------------------------------------------------------------------------
create or replace function portal_home(p_client uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  cid uuid := portal_my_client();
  preview boolean := false;
begin
  if cid is null then
    if p_client is null or not is_staff() then
      return null;
    end if;
    cid := p_client;
    preview := true;
  end if;

  if not preview then
    update profiles set portal_last_seen_at = now() where id = auth.uid();
  end if;

  return jsonb_build_object(
    'preview', preview,
    'me', (select full_name from profiles where id = auth.uid()),
    'client', (
      select jsonb_build_object('id', c.id, 'name', c.name, 'referral_code', c.referral_code, 'lang', c.portal_lang)
      from clients c where c.id = cid
    ),
    'projects', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'status', p.status,
        'next_step', nullif(trim(coalesce(p.client_next_step, '')), ''),
        'app_url', p.client_app_url,
        'updated_at', p.updated_at,
        -- Equipo visible: responsable del proyecto + Dirección (portal_visible).
        -- Los developers no salen.
        'team', coalesce((
          select jsonb_agg(jsonb_build_object('id', pr.id, 'name', pr.full_name, 'color', pr.color,
                   'lead', pr.id = p.owner_id) order by (pr.id = p.owner_id), pr.full_name)
          from profiles pr
          where pr.role in ('admin', 'director')
            and (pr.id = p.owner_id or pr.portal_visible)
        ), '[]'::jsonb),
        'files', coalesce((
          select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.filename, 'type', f.content_type,
                   'size', f.size_bytes, 'at', f.uploaded_at) order by f.uploaded_at desc)
          from files f where f.project_id = p.id and f.client_visible
        ), '[]'::jsonb)
      ) order by p.created_at)
      from projects p
      where p.client_id = cid and p.kind = 'cliente' and portal_visible_status(p.status)
    ), '[]'::jsonb)
  );
end;
$$;
revoke all on function portal_home(uuid) from public, anon;
grant execute on function portal_home(uuid) to authenticated;

commit;
