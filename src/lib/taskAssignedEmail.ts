import type { SupabaseClient } from "@supabase/supabase-js";
import { createAdminClient } from "@/lib/supabase/server";
import { escapeHtml, sendEmail } from "@/lib/email";

// Solo servidor. Email a la persona asignada a una tarea. Lo usan la web
// (projects/actions.ts) y el CLI de los chats (api/notify/task-assigned), así
// el aviso es el mismo venga de donde venga la tarea.
// `supabase` lleva la sesión de quien asigna: si no ve la tarea, RLS no la
// devuelve y no se envía nada. No avisa si te la asignas a ti, si no hay nadie
// asignado o si es una tarea del cliente, ni a quien lo haya apagado en Ajustes.
export async function sendTaskAssignedEmail(
  supabase: SupabaseClient,
  actorId: string,
  taskId: string,
  baseUrl: string,
): Promise<{ ok: boolean; skipped?: string | boolean; error?: string }> {
  const { data: task } = await supabase
    .from("tasks")
    .select("id, title, project_id, assignee_id, assigned_to_client")
    .eq("id", taskId)
    .maybeSingle();
  if (!task || !task.assignee_id || task.assigned_to_client) return { ok: false, skipped: "no-assignee" };
  if (task.assignee_id === actorId) return { ok: false, skipped: "self" };

  const { data: project } = await supabase
    .from("projects")
    .select("id, name, client_id")
    .eq("id", task.project_id)
    .maybeSingle();
  if (!project) return { ok: false, skipped: "no-project" };

  const [{ data: client }, { data: profiles }] = await Promise.all([
    project.client_id
      ? supabase.from("clients").select("name").eq("id", project.client_id).maybeSingle()
      : Promise.resolve({ data: null }),
    supabase.from("profiles").select("id, full_name, notify_task_assigned").in("id", [actorId, task.assignee_id]),
  ]);
  const nameOf = (id: string) =>
    (profiles as { id: string; full_name: string | null }[] | null)?.find((p) => p.id === id)?.full_name || "Alguien";
  // La persona puede haber apagado este aviso en Ajustes
  if ((profiles as { id: string; notify_task_assigned: boolean | null }[] | null)?.find((p) => p.id === task.assignee_id)?.notify_task_assigned === false)
    return { ok: false, skipped: "opted-out" };

  // El email de la persona asignada vive en auth.users: hace falta el cliente admin
  const admin = createAdminClient();
  const { data: assigneeUser } = await admin.auth.admin.getUserById(task.assignee_id);
  const to = assigneeUser?.user?.email;
  if (!to) return { ok: false, skipped: "no-email" };

  const link = `${baseUrl}/projects/${project.id}?tab=tareas&tarea=${task.id}`;

  const where = client?.name ? `${client.name} · ${project.name}` : project.name;
  const who = nameOf(actorId);
  const firstName = nameOf(task.assignee_id).split(" ")[0];

  const subject = `Nueva tarea: ${task.title}`;
  const text = `Hola ${firstName},\n\n${who} te ha asignado una tarea en ${where}:\n\n«${task.title}»\n\nÁbrela aquí: ${link}\n\n— Integraly Ops`;
  const html = `
<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;max-width:520px;margin:0 auto;padding:24px;color:#1C1C1F">
  <p style="margin:0 0 16px;font-size:15px">Hola ${escapeHtml(firstName)},</p>
  <p style="margin:0 0 16px;font-size:15px;color:#6B6B75"><b style="color:#1C1C1F">${escapeHtml(who)}</b> te ha asignado una tarea en <b style="color:#1C1C1F">${escapeHtml(where)}</b>:</p>
  <div style="border:1px solid #ECECF0;border-radius:12px;padding:16px 18px;margin:0 0 22px;font-size:16px;font-weight:600">${escapeHtml(task.title)}</div>
  <a href="${escapeHtml(link)}" style="display:inline-block;background:#17161F;color:#fff;text-decoration:none;padding:11px 22px;border-radius:99px;font-weight:600;font-size:14px">Abrir la tarea</a>
  <p style="margin:28px 0 0;font-size:12px;color:#9D9DA6">Integraly Ops · Te llega este aviso porque te han asignado una tarea. Puedes apagarlo en Ajustes.</p>
</div>`;

  const res = await sendEmail({ to, subject, html, text });
  if (!res.ok && !res.skipped) console.error("Aviso de tarea asignada: email no enviado", res.error);
  return res;
}
