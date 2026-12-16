import { createClient } from "@supabase/supabase-js";
import { sendTaskAssignedEmail } from "@/lib/taskAssignedEmail";

// Aviso por email de tarea asignada para las tareas que no se crean desde la
// web (el CLI de los chats, scripts/claude-ops.mjs). Sin cookies: llega con
// la sesión de quien asigna en «Authorization: Bearer <token>», y todo se lee
// con esa sesión (RLS), igual que desde la web.
export async function POST(request: Request) {
  const token = request.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
  if (!token) return Response.json({ ok: false, error: "Falta la sesión" }, { status: 401 });

  const supabase = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const {
    data: { user },
  } = await supabase.auth.getUser(token);
  if (!user) return Response.json({ ok: false, error: "Sesión no válida" }, { status: 401 });

  const body = (await request.json().catch(() => null)) as { taskId?: unknown } | null;
  const taskId = typeof body?.taskId === "string" ? body.taskId : "";
  if (!taskId) return Response.json({ ok: false, error: "Falta taskId" }, { status: 400 });

  try {
    const res = await sendTaskAssignedEmail(supabase, user.id, taskId, new URL(request.url).origin);
    return Response.json(res);
  } catch (e) {
    console.error("api/notify/task-assigned", e);
    return Response.json({ ok: false, error: "Error al avisar" }, { status: 500 });
  }
}
