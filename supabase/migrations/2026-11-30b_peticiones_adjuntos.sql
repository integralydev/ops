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
