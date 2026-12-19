import { createClient } from "npm:@supabase/supabase-js@2.120.1";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const ticketStatuses: Record<string, string> = {
  pending: "Pendiente",
  in_progress: "En proceso",
  resolved: "Resuelto / atendido",
};

function response(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function escapeHtml(value: string) {
  const entities: Record<string, string> = {
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  };
  return value.replace(/[&<>"']/g, (character) => entities[character] ?? character);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return response({ error: "Método no permitido." }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const resendApiKey = Deno.env.get("RESEND_API_KEY");
  const senderEmail = Deno.env.get("TICKET_FROM_EMAIL");
  const authorization = request.headers.get("Authorization");

  if (!supabaseUrl || !anonKey || !resendApiKey || !senderEmail) {
    console.error("Faltan secretos requeridos para responder tickets.");
    return response({ error: "El servicio de respuestas no está configurado." }, 503);
  }
  if (!authorization?.startsWith("Bearer ")) {
    return response({ error: "Se requiere una sesión de administrador." }, 401);
  }

  let payload: unknown;
  try {
    payload = await request.json();
  } catch {
    return response({ error: "El contenido de la solicitud no es válido." }, 400);
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return response({ error: "El contenido de la solicitud no es válido." }, 400);
  }
  const ticketId = (payload as Record<string, unknown>).ticketId;
  if (typeof ticketId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(ticketId)) {
    return response({ error: "El número de solicitud no es válido." }, 400);
  }

  const supabase = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData.user) {
    return response({ error: "La sesión expiró. Inicia sesión nuevamente." }, 401);
  }

  const { data: isAdmin, error: permissionError } = await supabase.rpc("is_ticket_admin");
  if (permissionError) {
    console.error("No se pudo verificar el permiso de administrador:", permissionError.message);
    return response({ error: "No se pudo verificar el permiso de administrador." }, 500);
  }
  if (isAdmin !== true) {
    return response({ error: "Esta cuenta no está autorizada para responder tickets." }, 403);
  }

  const { data: ticket, error: ticketError } = await supabase
    .from("support_tickets")
    .select("ticket_number, name, contact_email, admin_response, status")
    .eq("id", ticketId)
    .maybeSingle();
  if (ticketError) {
    console.error("No se pudo cargar el ticket para responder:", ticketError.message);
    return response({ error: "No se pudo cargar el ticket." }, 500);
  }
  if (!ticket) {
    return response({ error: "No se encontró el ticket." }, 404);
  }

  const adminResponse = ticket.admin_response.trim();
  const statusLabel = ticketStatuses[ticket.status];
  if (!adminResponse || adminResponse.length > 2000 || !statusLabel) {
    return response({ error: "Escribe una respuesta válida y revisa el estado del ticket." }, 400);
  }

  const safeName = escapeHtml(ticket.name);
  const safeTicketNumber = escapeHtml(ticket.ticket_number);
  const safeResponse = escapeHtml(adminResponse).replace(/\n/g, "<br>");
  let emailResponse: Response;
  try {
    emailResponse = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${resendApiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: senderEmail,
        to: [ticket.contact_email],
        subject: `Actualización de tu ticket ${ticket.ticket_number}`,
        text: [
          `Hola ${ticket.name},`,
          "",
          `Actualizamos el ticket ${ticket.ticket_number}.`,
          `Estado: ${statusLabel}`,
          "",
          adminResponse,
          "",
          "Si el problema continúa, responde a este correo indicando el número de ticket.",
        ].join("\n"),
        html: `<p>Hola ${safeName},</p><p>Actualizamos el ticket <strong>${safeTicketNumber}</strong>.</p><p><strong>Estado:</strong> ${statusLabel}</p><p>${safeResponse}</p><p>Si el problema continúa, responde a este correo indicando el número de ticket.</p>`,
      }),
    });
  } catch (error) {
    console.error("No se pudo contactar al proveedor de correo:", error);
    return response({ error: "La respuesta quedó guardada, pero no se pudo enviar el correo." }, 502);
  }

  if (!emailResponse.ok) {
    const providerError = await emailResponse.text();
    console.error("El proveedor de correo rechazó la respuesta:", emailResponse.status, providerError);
    return response({ error: "La respuesta quedó guardada, pero no se pudo enviar el correo." }, 502);
  }

  return response({ emailSent: true });
});
