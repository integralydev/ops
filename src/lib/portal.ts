// Portal del cliente: tipos de lo que devuelve portal_home() y los textos en
// los dos idiomas (castellano y catalán, según el cliente).

export type PortalLang = "es" | "ca";

export interface PortalPerson {
  id: string;
  name: string | null;
  color: string | null;
  /** Responsable del proyecto */
  lead: boolean;
}

export interface PortalFile {
  id: string;
  name: string;
  type: string | null;
  size: number | null;
  at: string;
}

export interface PortalProject {
  id: string;
  name: string;
  status: string;
  next_step: string | null;
  /** Dirección del sistema que usa el cliente (botón «Abrir el sistema»). */
  app_url?: string | null;
  updated_at: string;
  team: PortalPerson[];
  files: PortalFile[];
}

export interface PortalInvoice {
  id: string;
  number: string;
  concept: string;
  date: string;
  kind: "implementacion" | "mensualidad";
  status: "cobrada" | "pendiente" | "parcial" | "abono";
  eur: number;
  usd: number | null;
  pdf: boolean;
  /** Proyecto del OPS al que pertenece (null/ausente: sin asignar) */
  project_id?: string | null;
}

export interface PortalBilling {
  invoices: PortalInvoice[];
  fees: { title: string; eur: number; project_id?: string | null }[];
}

/** Petición del cliente tal como la ve él (sin «fuera de lo firmado» ni quién la creó). */
export interface PortalRequest {
  id: string;
  project_id: string;
  text: string;
  urgent: boolean;
  status: "pending" | "in_progress" | "done";
  /** Nota del equipo para el cliente */
  note: string | null;
  via: "portal" | "correo" | "whatsapp" | "reunion";
  by: string | null;
  at: string;
  files?: PortalRequestFile[];
}

export interface PortalRequestFile {
  id: string;
  name: string;
  type: string | null;
  size: number | null;
  /** Ruta en el bucket request-files (se abre con una URL firmada). */
  path: string;
}

export interface PortalHome {
  preview: boolean;
  me: string | null;
  client: { id: string; name: string; referral_code: string | null; lang: PortalLang };
  projects: PortalProject[];
  /** Facturas y pagos (null si no toca enseñarlas: p. ej. vista previa de alguien que no es propietario) */
  billing?: PortalBilling | null;
  /** Peticiones de todos sus proyectos (null: portal desactivado) */
  requests?: PortalRequest[] | null;
}

/** Fases en las que el cliente ve el proyecto (igual que portal_visible_status en SQL). */
export const PORTAL_STATUSES = ["propuesta", "presupuesto", "desarrollo", "testing", "mantenimiento"];
/** Ya es cliente de verdad (ha firmado): se le enseña "Recomiéndanos". */
export const SIGNED_STATUSES = ["desarrollo", "testing", "mantenimiento"];

export const CONTACT_EMAIL = "hello@integralyaisolutions.com";

export function referralLink(code: string) {
  return `https://integralyaisolutions.com/contacto/?ref=${encodeURIComponent(code)}`;
}

// Recorrido que ve el cliente (sin la jerga interna)
export const PORTAL_PATH: { value: string; es: string; ca: string }[] = [
  { value: "propuesta", es: "Propuesta", ca: "Proposta" },
  { value: "desarrollo", es: "Desarrollo", ca: "Desenvolupament" },
  { value: "testing", es: "Pruebas", ca: "Proves" },
  { value: "mantenimiento", es: "En marcha", ca: "En marxa" },
];

/** Posición en PORTAL_PATH ("presupuesto" cuenta como propuesta). */
export function portalStep(status: string) {
  return PORTAL_PATH.findIndex((p) => p.value === (status === "presupuesto" ? "propuesta" : status));
}

export const T = {
  es: {
    hello: (n: string) => `Hola, ${n}`,
    helloNoName: "Hola",
    intro: "Aquí tienes cómo va tu proyecto con Integraly.",
    introMany: "Aquí tienes cómo van tus proyectos con Integraly.",
    phase: "Dónde estamos",
    next: "Siguiente paso",
    nextEmpty: "Te iremos contando aquí los siguientes pasos.",
    team: "Tu equipo",
    lead: "Responsable del proyecto",
    contact: "Dirección",
    docs: "Documentos",
    docsEmpty: "Aquí aparecerán los documentos que compartamos contigo.",
    open: "Abrir",
    opening: "Abriendo…",
    questions: "¿Alguna duda? Escríbenos a",
    referTitle: "Recomiéndanos",
    referText:
      "Si conoces a una empresa a la que le pueda ir bien lo que hacemos, compártele este enlace. Por cada empresa que empiece a trabajar con nosotros, te descontamos una parte de tu mantenimiento mientras siga activa.",
    copy: "Copiar enlace",
    copied: "Enlace copiado",
    logout: "Salir",
    empty: "Todavía no hay nada que enseñarte aquí. Te avisaremos cuando lo haya.",
    preview: "Vista previa: así lo ve el cliente",
    back: "Volver al OPS",
    updated: "Actualizado",
    billing: "Facturas y pagos",
    pendingTitle: "Pendiente de pago",
    pendingNone: "Estás al día: no tienes nada pendiente.",
    fee: "Tu cuota mensual",
    perMonth: "/mes",
    invoices: "Facturas",
    invoicesEmpty: "Aquí aparecerán tus facturas.",
    st: { cobrada: "Pagada", pendiente: "Pendiente", parcial: "Pago parcial", abono: "Abono" },
    payNote: "Los datos para el pago están en cada factura.",
    download: "PDF",
    overview: "Visión general",
    nextSteps: "Siguientes pasos",
    seeProject: "Ver proyecto",
    prev: "Proyecto anterior",
    nextProject: "Proyecto siguiente",
    projectBilling: "Facturas de este proyecto",
    projectInvoicesEmpty: "Este proyecto aún no tiene facturas.",
    referShort: "¿Conoces a una empresa a la que le iría bien? Recomiéndanos y te descontamos parte de tu mantenimiento.",
    tabProject: "El proyecto",
    tabRequests: "Peticiones",
    reqTitle: "¿Qué queréis",
    reqTitleEm: "cambiar",
    reqLead: "Escribid aquí cualquier cambio o idea. Lo veréis en esta lista y sabréis en todo momento en qué punto está.",
    reqPlaceholder: "Por ejemplo: en el resumen, que salga también…",
    reqWhenever: "Cuando podáis",
    reqUrgent: "Es urgente",
    reqSend: "Enviar petición",
    reqSending: "Enviando…",
    reqSent: "Recibido. Ya está en la lista.",
    reqError: "No se ha podido enviar. Inténtalo de nuevo o escríbenos a",
    reqPreviewNote: "Vista previa: aquí el cliente escribe sus peticiones (desde la vista previa no se pueden enviar).",
    reqAll: "Todas",
    reqPending: "Pendientes",
    reqInProgress: "En curso",
    reqDone: "Hechas",
    reqEmpty: "No hay ninguna petición aquí.",
    reqSt: { pending: "Pendiente", in_progress: "En curso", done: "Hecho" },
    reqUrgentTag: "Urgente",
    reqVia: { portal: "", correo: "recibido por correo", whatsapp: "recibido por WhatsApp", reunion: "recogido en una reunión" },
    reqToday: "hoy",
    reqOpen: (n: number) => (n === 1 ? "1 abierta" : `${n} abiertas`),
    reqAttach: "Adjuntar captura o archivo",
    reqAttachHint: "También podéis pegar una captura (Ctrl+V / ⌘V) o arrastrarla aquí.",
    reqUploading: "Subiendo…",
    reqRemoveFile: "Quitar",
    reqTooMany: "Máximo 5 archivos por petición.",
    reqTooBig: (n: string) => `«${n}» pesa más de 25 MB.`,
    reqBadType: (n: string) => `«${n}»: este tipo de archivo no se puede adjuntar. Imágenes, PDF, vídeo, audio, Office o ZIP.`,
    reqUploadError: (n: string) => `No se ha podido subir «${n}».`,
    reqWaitUploads: "Esperad a que terminen de subir los archivos.",
    reqFileError: "No se ha podido abrir el archivo.",
    openApp: "Abrir el sistema",
    openAppHint: "La versión en la que estamos trabajando",
    reqColEmpty: "Nada por aquí",
    reqBoardHint: "Nosotros movemos las tarjetas a medida que avanzamos. Haced clic en una para verla entera.",
    reqTeamNote: "Nota del equipo",
    reqFilesTitle: "Archivos",
    reqClose: "Cerrar",
    reqPropStatus: "Estado",
    reqPropBy: "Pedido por",
    reqPropDate: "Fecha",
  },
  ca: {
    hello: (n: string) => `Hola, ${n}`,
    helloNoName: "Hola",
    intro: "Aquí tens com va el teu projecte amb Integraly.",
    introMany: "Aquí tens com van els teus projectes amb Integraly.",
    phase: "On som",
    next: "Següent pas",
    nextEmpty: "T'anirem explicant aquí els següents passos.",
    team: "El teu equip",
    lead: "Responsable del projecte",
    contact: "Direcció",
    docs: "Documents",
    docsEmpty: "Aquí apareixeran els documents que compartim amb tu.",
    open: "Obrir",
    opening: "Obrint…",
    questions: "Algun dubte? Escriu-nos a",
    referTitle: "Recomana'ns",
    referText:
      "Si coneixes una empresa a qui li pugui anar bé el que fem, comparteix-li aquest enllaç. Per cada empresa que comenci a treballar amb nosaltres, et descomptem una part del manteniment mentre segueixi activa.",
    copy: "Copiar enllaç",
    copied: "Enllaç copiat",
    logout: "Sortir",
    empty: "Encara no hi ha res a ensenyar-te aquí. T'avisarem quan n'hi hagi.",
    preview: "Vista prèvia: així ho veu el client",
    back: "Tornar a l'OPS",
    updated: "Actualitzat",
    billing: "Factures i pagaments",
    pendingTitle: "Pendent de pagament",
    pendingNone: "Estàs al dia: no tens res pendent.",
    fee: "La teva quota mensual",
    perMonth: "/mes",
    invoices: "Factures",
    invoicesEmpty: "Aquí apareixeran les teves factures.",
    st: { cobrada: "Pagada", pendiente: "Pendent", parcial: "Pagament parcial", abono: "Abonament" },
    payNote: "Les dades per al pagament són a cada factura.",
    download: "PDF",
    overview: "Visió general",
    nextSteps: "Següents passos",
    seeProject: "Veure projecte",
    prev: "Projecte anterior",
    nextProject: "Projecte següent",
    projectBilling: "Factures d'aquest projecte",
    projectInvoicesEmpty: "Aquest projecte encara no té factures.",
    referShort: "Coneixes una empresa a qui li aniria bé? Recomana'ns i et descomptem part del manteniment.",
    tabProject: "El projecte",
    tabRequests: "Peticions",
    reqTitle: "Què voleu",
    reqTitleEm: "canviar",
    reqLead: "Escriviu aquí qualsevol canvi o idea. Ho veureu en aquesta llista i sabreu en tot moment en quin punt està.",
    reqPlaceholder: "Per exemple: al resum executiu, que surti també…",
    reqWhenever: "Quan pugueu",
    reqUrgent: "És urgent",
    reqSend: "Enviar petició",
    reqSending: "Enviant…",
    reqSent: "Rebut. Ja és a la llista.",
    reqError: "No s'ha pogut enviar. Torneu-ho a provar o escriviu-nos a",
    reqPreviewNote: "Vista prèvia: aquí el client escriu les seves peticions (des de la vista prèvia no se'n poden enviar).",
    reqAll: "Totes",
    reqPending: "Pendents",
    reqInProgress: "En curs",
    reqDone: "Fetes",
    reqEmpty: "No hi ha cap petició aquí.",
    reqSt: { pending: "Pendent", in_progress: "En curs", done: "Fet" },
    reqUrgentTag: "Urgent",
    reqVia: { portal: "", correo: "rebut per correu", whatsapp: "rebut per WhatsApp", reunion: "recollit en una reunió" },
    reqToday: "avui",
    reqOpen: (n: number) => (n === 1 ? "1 oberta" : `${n} obertes`),
    reqAttach: "Adjuntar captura o arxiu",
    reqAttachHint: "També podeu enganxar una captura (Ctrl+V / ⌘V) o arrossegar-la aquí.",
    reqUploading: "Pujant…",
    reqRemoveFile: "Treure",
    reqTooMany: "Màxim 5 arxius per petició.",
    reqTooBig: (n: string) => `«${n}» pesa més de 25 MB.`,
    reqBadType: (n: string) => `«${n}»: aquest tipus d'arxiu no es pot adjuntar. Imatges, PDF, vídeo, àudio, Office o ZIP.`,
    reqUploadError: (n: string) => `No s'ha pogut pujar «${n}».`,
    reqWaitUploads: "Espereu que acabin de pujar els arxius.",
    reqFileError: "No s'ha pogut obrir l'arxiu.",
    openApp: "Obrir el sistema",
    openAppHint: "La versió en què estem treballant",
    reqColEmpty: "Res per aquí",
    reqBoardHint: "Nosaltres movem les targetes a mesura que avancem. Feu clic en una per veure-la sencera.",
    reqTeamNote: "Nota de l'equip",
    reqFilesTitle: "Arxius",
    reqClose: "Tancar",
    reqPropStatus: "Estat",
    reqPropBy: "Demanat per",
    reqPropDate: "Data",
  },
} as const;
