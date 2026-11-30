// Tipos manuales que reflejan supabase/schema.sql.
// Si prefieres tipos generados automáticamente, puedes sustituir este
// archivo por el resultado de `supabase gen types typescript`.

/** cliente: persona de un cliente con acceso a su portal (/portal). Nunca es miembro de un proyecto. */
export type Role = "admin" | "director" | "developer" | "comercial" | "cliente";

export const ROLE_LABELS: Record<Role, string> = {
  admin: "Administrador",
  director: "Director de proyecto",
  developer: "Developer",
  comercial: "Comercial",
  cliente: "Cliente",
};
/** cliente: lo de siempre · laboratorio: producto propio (SaaS), sin cliente */
export type ProjectKind = "cliente" | "laboratorio";

export type ProjectStatus =
  // laboratorio
  | "idea"
  | "construccion"
  | "validacion"
  | "escalado"
  | "aparcado"
  // cliente
  | "descubrimiento"
  | "propuesta"
  | "presupuesto"
  | "desarrollo"
  | "testing"
  | "mantenimiento"
  | "pausado"
  | "cerrado";

export interface Profile {
  id: string;
  role: Role;
  full_name: string | null;
  /** Color del avatar (#RRGGBB); null = automático según el id. */
  color: string | null;
  /** Email cuando te asignan una tarea. */
  notify_task_assigned: boolean;
  /** Email cuando comentan en una tarea tuya. */
  notify_task_comments: boolean;
  created_at: string;
  added_by: string | null;
  /** Solo rol cliente: su empresa. */
  client_id?: string | null;
  portal_last_seen_at?: string | null;
}

export type ClientStatus = "lead" | "prospect" | "client" | "paused" | "former";

export interface ClientContact {
  name: string;
  role: string;
  email: string;
  phone: string;
}

export interface Client {
  id: string;
  name: string;
  status: ClientStatus;
  contacts: ClientContact[];
  // Sin uso desde que hay varios contactos (contacts); se conservan los datos.
  contact_name: string | null;
  email: string | null;
  phone: string | null;
  notes: string | null;
  created_at: string;
  /** Código del enlace de referidos (integralyaisolutions.com/contacto/?ref=…). */
  referral_code?: string | null;
  /** Idioma de su portal. */
  portal_lang?: "es" | "ca";
  /** Sin portal (clientes que entran por Ana). */
  portal_off?: boolean;
}

export interface Project {
  id: string;
  name: string;
  kind: ProjectKind;
  client_id: string | null;
  status: ProjectStatus;
  owner_id: string | null;
  developer_ids: string[];
  next_step: string | null;
  description: string | null;
  notes_doc: string | null;
  notes_updated_at: string | null;
  notes_updated_by: string | null;
  scope_closed_at: string | null;
  scope_closed_by: string | null;
  scope_source_file_id: string | null;
  /** Qué se vendió para arrancar: implementación (camino A) o diagnóstico (camino B). */
  onboarding_track: OnboardingTrack | null;
  /** Siguiente paso que ve el cliente en su portal (next_step es interno). */
  client_next_step?: string | null;
  /** Dirección del sistema que usa el cliente; el portal enseña «Abrir el sistema». Solo https. */
  client_app_url?: string | null;
  /** "Ahora no" en el aviso de invitar al cliente a su portal. */
  portal_prompt_dismissed?: boolean;
  created_at: string;
  updated_at: string;
  created_by: string | null;
}

/** Flujo de una tarea: backlog → next → doing → testing → deploy → production (= hecha). */
export type TaskStage = "backlog" | "next" | "doing" | "testing" | "deploy" | "production";

export interface Task {
  id: string;
  project_id: string;
  title: string;
  assignee_id: string | null;
  assigned_to_client: boolean;
  done: boolean;
  done_at: string | null;
  /** Fase de la tarea. done e in_progress se derivan de ella (trigger). */
  stage: TaskStage;
  in_progress: boolean;
  due_date: string | null;
  description: string;
  /** Orden manual: menor = más arriba. */
  position: number;
  created_at: string;
  created_by: string | null;
}

export interface FileRow {
  id: string;
  project_id: string;
  storage_path: string;
  filename: string;
  content_type: string | null;
  size_bytes: number | null;
  uploaded_by: string | null;
  uploaded_at: string;
  task_id: string | null;
  /** El cliente lo ve en su portal. */
  client_visible?: boolean;
}

export interface Note {
  id: string;
  project_id: string;
  author_id: string | null;
  text: string;
  image_paths: string[] | null;
  created_at: string;
  edited_at: string | null;
}

export type ScopeStatus = "incluido" | "excluido" | "por_decidir";

// Punto del scope de un proyecto. Sin importes a propósito.
export interface ScopeItem {
  id: string;
  project_id: string;
  title: string;
  description: string;
  status: ScopeStatus;
  block: string;
  is_extension: boolean;
  position: number;
  created_at: string;
  created_by: string | null;
}

export type ActivityKind =
  | "project_created"
  | "status_changed"
  | "owner_changed"
  | "developer_added"
  | "demo_link" // histórico: antes de que existieran los enlaces del proyecto
  | "link_added"
  | "notes_edited"
  | "next_step"
  | "task_created"
  | "task_done"
  | "file_uploaded"
  | "update_posted"
  | "task_comment";

// Registro de actividad: lo rellenan triggers de la base de datos
export interface Activity {
  id: string;
  project_id: string;
  actor_id: string | null;
  kind: ActivityKind;
  data: Record<string, unknown>;
  created_at: string;
}

// Hitos: lo importante que ha pasado en la agencia. Solo propietarios (RLS).
export type MilestoneArea = "clientes" | "ventas" | "captacion" | "equipo" | "estrategia" | "dinero" | "laboratorio" | "otros";
export interface Milestone {
  id: string;
  happened_on: string;
  title: string;
  detail: string | null;
  area: MilestoneArea;
  project_id: string | null;
  created_by: string | null;
  created_at: string;
}

export interface Database {
  public: {
    Tables: {
      profiles: { Row: Profile; Insert: Partial<Profile> & { id: string }; Update: Partial<Profile> };
      clients: { Row: Client; Insert: Partial<Client>; Update: Partial<Client> };
      projects: { Row: Project; Insert: Partial<Project>; Update: Partial<Project> };
      tasks: { Row: Task; Insert: Partial<Task>; Update: Partial<Task> };
      files: { Row: FileRow; Insert: Partial<FileRow>; Update: Partial<FileRow> };
      notes: { Row: Note; Insert: Partial<Note>; Update: Partial<Note> };
    };
    Functions: {
      is_admin: { Args: Record<string, never>; Returns: boolean };
      is_project_member: { Args: { pid: string }; Returns: boolean };
      update_next_step: { Args: { pid: string; val: string }; Returns: void };
    };
  };
}

// ---------------------------------------------------------------------------
// Sección Comercial: empresas del embudo, antes de ser proyecto. Sin datos
// económicos a propósito.
// ---------------------------------------------------------------------------
export type ProspectStatus =
  | "sin_contactar"
  | "contactada"
  | "reunion_hecha"
  | "propuesta_enviada"
  | "cerrada"
  | "descartada";
export type ProspectZone = "rodalies" | "alejados";
export type ProspectPriority = "A" | "B" | "C";
export type ProspectSource = "ana" | "silleda" | "pipeline" | "propio" | "prospeccion";

export interface Prospect {
  id: string;
  name: string;
  zone: ProspectZone | null;
  /** Calle y número (la población va en city). */
  address: string;
  city: string;
  province: string;
  phone: string;
  mobile: string;
  email: string;
  app_code: string | null;
  source: ProspectSource;
  /** Privada: solo la ven los admin (prospección de Eloi). */
  is_private: boolean;
  sector: string;
  website: string;
  /** Tamaño aproximado, texto libre ("10-50", "~30"…). */
  employees: string;
  /** A = llamar primero · B = después · C = poco encaje · null = sin prioridad. */
  priority: ProspectPriority | null;
  status: ProspectStatus;
  owner_id: string | null;
  next_action: string;
  next_action_date: string | null;
  client_id: string | null;
  project_id: string | null;
  created_by: string | null;
  created_at: string;
  updated_at: string;
  last_touched_at: string;
}

export interface ProspectEvent {
  id: string;
  prospect_id: string;
  actor_id: string | null;
  kind: "note" | "created" | "status" | "owner" | "next_action";
  text: string;
  data: Record<string, unknown>;
  created_at: string;
  edited_at: string | null;
}

// Enlaces importantes de un proyecto. Solo enlaces, nunca credenciales.
export type LinkCategory = "produccion" | "infraestructura" | "repositorio" | "documentos" | "cliente";

export interface ProjectLink {
  id: string;
  project_id: string;
  label: string;
  url: string;
  category: LinkCategory;
  /** El enlace rápido del proyecto (botón de la cabecera, tarjetas y tabla). */
  featured: boolean;
  created_by: string | null;
  created_at: string;
  updated_at: string;
}

// Acceso de una persona externa a un sistema de un proyecto (solo admin y
// director). Nunca credenciales: solo que el acceso existe y dónde.
export type AccessLevel = "lectura" | "escritura" | "admin" | "propietario";

export interface ProjectAccess {
  id: string;
  project_id: string;
  person: string;
  company: string;
  system: string;
  level: AccessLevel;
  granted_by: string | null;
  granted_at: string;
  /** Fecha de revocación; null = sigue activo. */
  revoked_at: string | null;
  revoked_by: string | null;
  revoke_how: string;
  created_by: string | null;
  created_at: string;
}

export type OnboardingTrack = "implementacion" | "diagnostico";
export type OnboardingStepKey = "propuesta" | "contrato" | "primer_pago" | "reunion_inicio";
export type OnboardingChannel = "portal" | "correo" | "whatsapp" | "llamada" | "en_persona" | "stripe" | "banco" | "otro";

// Paso del arranque de un proyecto (solo admin y director). Sin fila = pendiente.
export interface OnboardingStep {
  id: string;
  project_id: string;
  step: OnboardingStepKey;
  /** Fecha en que quedó hecho; null = pendiente. */
  done_on: string | null;
  done_by: string | null;
  channel: OnboardingChannel | null;
  note: string;
  /** Documento de respaldo, de Archivos del proyecto. */
  file_id: string | null;
  /** Solo reunión de inicio: cuándo está agendada. */
  scheduled_at: string | null;
  updated_by: string | null;
  updated_at: string;
  created_at: string;
}

// Idea de contenido de un proyecto de laboratorio. Sin estados: al
// publicarla, se borra.
export interface ContentIdea {
  id: string;
  project_id: string;
  text: string;
  created_by: string | null;
  created_at: string;
}

// Comentario en una tarea
export interface TaskComment {
  id: string;
  task_id: string;
  project_id: string;
  author_id: string | null;
  text: string;
  created_at: string;
  edited_at: string | null;
}

// Petición de un cliente (pestaña Peticiones del OPS y Peticions del portal).
// No es una tarea: Francesc crea las tareas de desarrollo aparte.
export type RequestStatus = "pending" | "in_progress" | "done";
export type RequestVia = "portal" | "correo" | "whatsapp" | "reunion";

export interface ClientRequest {
  id: string;
  project_id: string;
  client_id: string | null;
  text: string;
  urgent: boolean;
  status: RequestStatus;
  /** Fuera de lo firmado. Solo lo ve el equipo. */
  out_of_scope: boolean;
  /** Nota que sí ve el cliente en su portal. */
  client_note: string | null;
  via: RequestVia;
  requested_by: string | null;
  created_at: string;
  created_by: string | null;
  updated_at: string;
  /** Primera vez que alguien del equipo la vio (null = nueva). */
  seen_at: string | null;
}

/** Archivo adjunto a una petición (bucket request-files). */
export interface RequestFile {
  id: string;
  request_id: string;
  project_id: string;
  storage_path: string;
  filename: string;
  content_type: string | null;
  size_bytes: number | null;
  uploaded_by: string | null;
  created_at: string;
}
