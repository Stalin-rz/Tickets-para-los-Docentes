import { createClient } from "npm:@supabase/supabase-js@2.120.1";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const allowedServices = new Set([
  "Correo institucional",
  "AMIE",
  "SIEE",
  "Equipo o conectividad",
  "Otro servicio TIC",
]);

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
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendApiKey = Deno.env.get("RESEND_API_KEY");
  const senderEmail = Deno.env.get("TICKET_FROM_EMAIL");

  if (!supabaseUrl || !serviceRoleKey || !resendApiKey || !senderEmail) {
    console.error("Faltan secretos requeridos para crear tickets.");
    return response({ error: "El servicio de solicitudes no está configurado." }, 503);
  }

  let parsedPayload: unknown;
  try {
    parsedPayload = await request.json();
  } catch {
    return response({ error: "El contenido de la solicitud no es válido." }, 400);
  }
  if (!parsedPayload || typeof parsedPayload !== "object" || Array.isArray(parsedPayload)) {
    return response({ error: "El contenido de la solicitud no es válido." }, 400);
  }
  const payload = parsedPayload as Record<string, unknown>;

  const name = typeof payload.name === "string" ? payload.name.trim() : "";
  const contactEmail = typeof payload.email === "string" ? payload.email.trim().toLowerCase() : "";
  const school = typeof payload.school === "string" ? payload.school.trim() : "";
  const institutionalEmail = typeof payload.institutionalEmail === "string"
    ? payload.institutionalEmail.trim().toLowerCase()
    : "";
  const service = typeof payload.service === "string" ? payload.service.trim() : "";
  const description = typeof payload.description === "string" ? payload.description.trim() : "";

  if (
    name.length < 1 || name.length > 100 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contactEmail) || contactEmail.length > 254 ||
    school.length < 1 || school.length > 150 ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(institutionalEmail) || institutionalEmail.length > 254 ||
    !allowedServices.has(service) ||
    description.length < 10 || description.length > 1500
  ) {
    return response({ error: "Revisa los datos del formulario e inténtalo nuevamente." }, 400);
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const emailHashBytes = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(contactEmail),
  );
  const emailHash = Array.from(new Uint8Array(emailHashBytes))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  const { data: canSubmit, error: rateLimitError } = await supabase.rpc(
    "consume_ticket_submission_limit",
    { p_email_hash: emailHash },
  );
  if (rateLimitError) {
    console.error("No se pudo comprobar el límite de solicitudes:", rateLimitError.message);
    return response({ error: "No se pudo registrar la solicitud. Inténtalo más tarde." }, 500);
  }
  if (canSubmit !== true) {
    return response({ error: "Se alcanzó el límite temporal de solicitudes para este correo. Inténtalo más tarde." }, 429);
  }

  const { data: ticket, error: insertError } = await supabase
    .from("support_tickets")
    .insert({
      name,
      contact_email: contactEmail,
      school,
      institutional_email: institutionalEmail,
      service,
      description,
    })
    .select("ticket_number")
    .single();

  if (insertError || !ticket || typeof ticket.ticket_number !== "string") {
    console.error("No se pudo guardar la solicitud:", insertError?.message ?? "No se recibió el ticket.");
    return response({ error: "No se pudo registrar la solicitud. Inténtalo más tarde." }, 500);
  }

  const ticketNumber = ticket.ticket_number;
  const safeName = escapeHtml(name);
  const safeService = escapeHtml(service);
  const safeDescription = escapeHtml(description);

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
        to: [contactEmail],
        subject: `Solicitud de soporte TIC ${ticketNumber}`,
        text: [
          `Hola ${name},`,
          "",
          `Tu solicitud de soporte fue registrada con el número ${ticketNumber}.`,
          `Servicio: ${service}`,
          `Descripción: ${description}`,
          "",
          "Conserva este número para consultar tu solicitud.",
        ].join("\n"),
        html: `<p>Hola ${safeName},</p><p>Tu solicitud de soporte fue registrada con el número <strong>${ticketNumber}</strong>.</p><p><strong>Servicio:</strong> ${safeService}</p><p><strong>Descripción:</strong><br>${safeDescription.replace(/\n/g, "<br>")}</p><p>Conserva este número para consultar tu solicitud.</p>`,
      }),
    });
  } catch (error) {
    console.error("No se pudo contactar al proveedor de correo:", error);
    return response({
      ticketNumber,
      emailSent: false,
      error: "La solicitud se registró, pero no se pudo enviar el correo de confirmación.",
    }, 502);
  }

  if (!emailResponse.ok) {
    const providerError = await emailResponse.text();
    console.error("El proveedor de correo rechazó la confirmación:", emailResponse.status, providerError);
    return response({
      ticketNumber,
      emailSent: false,
      error: "La solicitud se registró, pero no se pudo enviar el correo de confirmación.",
    }, 502);
  }

  return response({ ticketNumber, emailSent: true });
});
