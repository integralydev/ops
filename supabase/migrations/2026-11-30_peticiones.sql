-- ============================================================================
-- Migración: peticiones del cliente (30 nov 2026)
--
-- Un solo sitio donde el cliente pide cambios y ve en qué punto están, y donde
-- el equipo ve lo mismo. Simple a propósito: sin entrada automática por
-- correo, sin rondas y sin tipos.
--
--   · Tabla requests: una fila por petición, siempre de un proyecto.
--   · Equipo (RLS directa):
--       - admin y director: ven, crean, cambian y borran.
--       - devs del proyecto: solo ven (is_project_member).
--       - comercial y cliente: nada.
--   · Cliente: NO lee la tabla. Todo pasa por dos funciones security definer
--     sobre portal_my_client(), que respetan clients.portal_off:
--       - portal_requests(): lista de las peticiones de SUS proyectos, sin
--         out_of_scope ni created_by (solo client_note, que es para él).
--       - portal_request_create(): crea una petición en uno de SUS proyectos.
--         No puede cambiar el estado ni borrar nada.
--     Vista previa del equipo (admin y director) con p_client, como el resto
--     del portal; la vista previa no puede crear.
--
-- Ejecutar ANTES de publicar el código. Es idempotente.
-- ============================================================================

begin;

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

commit;
