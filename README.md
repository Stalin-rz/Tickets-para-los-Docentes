# Tickets-para-los-Docentes

Sitio web publico para la Mesa de Servicios TIC dirigida a docentes del Ecuador.

## Cambios realizados

- Se creo una pagina adaptable para moviles y escritorio, con diseño centrado en la labor docente y sus herramientas educativas.
- Se agregaron iconos de Font Awesome y contenido relacionado con correo institucional, AMIE, SIEE y otros servicios TIC.
- Los botones `Pedir soporte` y `Crear una solicitud` abren el formulario de soporte.
- El formulario solicita nombre, correo de contacto, institucion educativa, correo institucional afectado (obligatorio), servicio relacionado y descripcion del requerimiento.
- Se preparo la integracion con Supabase para registrar tickets numerados, enviar confirmaciones por correo y permitir que administradores actualicen el estado y notas de resolucion.
- El panel privado tiene un menu lateral para abrir tickets nuevos, pendientes, en proceso, resueltos, Base de Tickets, solicitudes de acceso o archivos. Al cambiar un ticket nuevo a pendiente, este deja la lista de nuevos. Los tickets se cargan en paginas de 50, del mas reciente al mas antiguo.
- Los tickets se asignan al administrador con menos solicitudes nuevas, pendientes o en proceso. Cada administrador solo puede consultar y actualizar sus tickets asignados. La migracion conserva todos los tickets existentes y sus estados; solo agrega la asignacion, sin borrarlos ni convertirlos en nuevos.
- Cada ticket tiene un boton `Responder` junto al resumen para abrir directamente el campo de respuesta al docente.
- El panel `Base de Tickets` conserva y pagina los tickets cuya respuesta quedo guardada; solo es visible para administradores.
- Los administradores pueden escribir una respuesta publica para el docente y enviarla al correo de contacto, incluyendo el estado actualizado del ticket.
- Los administradores pueden aprobar solicitudes de acceso y subir, listar y eliminar archivos publicos del sitio.
- El proyecto Supabase y la configuracion publica del cliente ya estan conectados. Falta aplicar la migracion de registro de administradores; el correo de tickets requiere un remitente verificado en Resend.

El formulario se adapta a pantallas pequenas y permite desplazarse dentro de la ventana si su contenido supera la altura disponible.

## Activar la integracion

1. En el Dashboard de Supabase abre **SQL Editor > New query**. Si la migracion `supabase/migrations/20261219000000_ticketing.sql` aun no esta aplicada, copia su contenido, ejecutalo y espera a que termine.
2. Ejecuta una sola vez, del mismo modo, el contenido de `supabase/migrations/20261219010000_admin_registration.sql` antes de abrir el registro. Esta revoca el acceso administrativo previo de `jonathan.cunuhay0041@utc.edu.ec` y marca el inicio del registro inicial. No la vuelvas a ejecutar despues de crear el administrador.
3. Ejecuta tambien `supabase/migrations/20261219020000_admin_responses.sql` para habilitar las respuestas publicas guardadas en los tickets.
4. Ejecuta `supabase/migrations/20261219030000_ticket_distribution.sql` para que los tickets nuevos empiecen en estado nuevo, se distribuyan entre administradores y cada administrador solo pueda ver sus tickets asignados. Los tickets existentes se reparten si ya hay administradores; los que queden sin asignar se distribuyen cuando se registra un administrador.
5. En **Authentication > Settings**, habilita los registros y exige confirmacion de correo. La configuracion remota actual tiene `disable_signup = true`; debes cambiarlo en el Dashboard para que el registro funcione en produccion. `supabase/config.toml` deja habilitado el registro para el entorno local. Deja abierto el dominio durante el registro inicial para que la primera cuenta nueva pueda usar cualquier correo.
6. La primera cuenta nueva creada despues de la migracion y confirmada se convierte en el administrador inicial. Despues de verificar que puede ingresar, restringe los registros a `educacion.gob.ec`; las cuentas posteriores deben usar `@educacion.gob.ec` y ser aprobadas desde el panel.
7. Configura una cuenta de envio verificada en Resend y define `RESEND_API_KEY` y `TICKET_FROM_EMAIL` para las Edge Functions. Verifica el dominio del remitente: el modo de prueba de Resend no permite enviar a correos de docentes. No guardes estas claves en `index.html`.
8. La URL y la clave publishable del proyecto ya estan configuradas en `index.html`. Despliega `supabase/functions/create-ticket` y `supabase/functions/respond-ticket`. La funcion de respuesta requiere la sesion de un administrador. La clave publishable puede estar en el navegador; nunca expongas `service_role`.
9. El bucket `site-files` permite lectura publica y administracion solo a cuentas autorizadas. Sube alli solo archivos publicos del sitio, nunca datos de solicitudes ni contrasenas.

La primera cuenta creada despues de abrir la ventana de registro debe confirmar su correo e iniciar sesion para convertirse en administradora. Las cuentas siguientes solo pueden solicitar acceso con `@educacion.gob.ec` y requieren aprobacion. El servidor aplica este orden con una marca de tiempo; las politicas RLS y la lista autorizada protegen tickets y archivos.

Si aparece `PGRST202` o `Could not find the function public.admin_bootstrap_available`, la segunda migracion no se ha aplicado o la API aun conserva su cache anterior. Despues de ejecutar la migracion, recarga la pagina; si persiste, ejecuta `NOTIFY pgrst, 'reload schema';` en SQL Editor y vuelve a intentar.

Hasta completar estos pasos, las solicitudes solo ofrecen el envio manual por correo y no reciben numero de ticket. El panel no permite iniciar sesion hasta que el esquema y el usuario administrador esten configurados.

El administrador inicial es la primera cuenta nueva que se registra y confirma su correo despues de aplicar la migracion de registro. Para agregar otros administradores directamente, crea/invita y confirma su cuenta en Supabase Auth, luego registra su `user_id` y correo en `public.admin_allowlist`; elimina la fila anterior solo si debe perder acceso. El correo al que llegan las confirmaciones es el que el docente escribe en el formulario. El correo de soporte del envio manual (`supportEmail` en `index.html`) y el remitente verificado de Resend (`TICKET_FROM_EMAIL`) son ajustes independientes.

## Tecnologias

- HTML5
- Tailwind CSS Browser 4.3.5 mediante CDN fijado y con SRI
- Font Awesome 6.4.0 mediante CDN fijado y con SRI
- Supabase JS 2.120.1 mediante CDN fijado y con SRI
- Supabase Edge Function con `@supabase/supabase-js` 2.120.1 fijado

## Uso

Abre el archivo `index.html` en un navegador web.
