# Tickets-para-los-Docentes

Sitio web publico para la Mesa de Servicios TIC dirigida a docentes del Ecuador.

## Cambios realizados

- Se creo una pagina adaptable para moviles y escritorio, con diseño centrado en la labor docente y sus herramientas educativas.
- Se agregaron iconos de Font Awesome y contenido relacionado con correo institucional, AMIE, SIEE y otros servicios TIC.
- Los botones `Pedir soporte` y `Crear una solicitud` abren el formulario de soporte.
- El formulario solicita nombre, correo de contacto, institucion educativa, correo institucional afectado (obligatorio), servicio relacionado y descripcion del requerimiento.
- Se preparo la integracion con Supabase para registrar tickets numerados, enviar confirmaciones por correo y permitir que administradores actualicen el estado y notas de resolucion.
- El panel de administradores tambien permite subir, listar y eliminar archivos publicos del sitio.
- La integracion aun no esta activa: falta crear el proyecto Supabase y configurar las claves publicas del cliente y los secretos del proveedor de correo.

El formulario se adapta a pantallas pequenas y permite desplazarse dentro de la ventana si su contenido supera la altura disponible.

## Activar la integracion

1. En el proyecto Supabase existente, desactiva el registro publico de usuarios y exige la confirmacion del correo en Supabase Auth.
2. Invita primero en Supabase Auth al administrador `jonathan.cunuhay0041@utc.edu.ec` y completa la confirmacion de su correo.
3. Aplica la migracion `supabase/migrations/20261219000000_ticketing.sql`. Esta solo agrega a la lista autorizada una cuenta Auth que ya existe; la politica RLS comprueba su ID y correo confirmado.
4. Configura una cuenta de envio verificada en Resend y define los secretos `RESEND_API_KEY` y `TICKET_FROM_EMAIL` para las Edge Functions. No guardes estas claves en `index.html`.
5. La URL y la clave publishable del proyecto ya estan configuradas en `index.html`. Despliega `supabase/functions/create-ticket`. La clave publishable puede estar en el navegador. Nunca expongas `service_role`.
6. El bucket `site-files` permite lectura publica y administracion solo a cuentas autorizadas. Sube alli solo archivos publicos del sitio, nunca datos de solicitudes ni contrasenas.

Hasta completar estos pasos, las solicitudes solo ofrecen el envio manual por correo y no reciben numero de ticket. El panel no permite iniciar sesion hasta que el esquema y el usuario administrador esten configurados.

El correo administrador es configurable: antes de ejecutar la migracion puedes reemplazar el correo inicial. Para agregar o cambiarlo despues, crea/invita y confirma la cuenta en Supabase Auth, luego registra su `user_id` y correo en `public.admin_allowlist`; elimina la fila anterior solo si debe perder acceso. El correo al que llegan las confirmaciones es el que el docente escribe en el formulario. El correo de soporte del envio manual (`supportEmail` en `index.html`) y el remitente verificado de Resend (`TICKET_FROM_EMAIL`) son ajustes independientes.

## Tecnologias

- HTML5
- Tailwind CSS Browser 4.3.5 mediante CDN fijado y con SRI
- Font Awesome 6.4.0 mediante CDN fijado y con SRI
- Supabase JS 2.120.1 mediante CDN fijado y con SRI
- Supabase Edge Function con `@supabase/supabase-js` 2.120.1 fijado

## Uso

Abre el archivo `index.html` en un navegador web.
