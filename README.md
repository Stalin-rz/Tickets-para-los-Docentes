# Tickets-para-los-Docentes

Sitio web publico para la Mesa de Servicios TIC dirigida a docentes del Ecuador.

## Cambios realizados

- Se creo la pagina principal adaptable para moviles y escritorio, con identidad institucional y estilos de Tailwind CSS.
- Se agregaron iconos de Font Awesome y contenido relacionado con correo institucional, AMIE, SIEE y otros servicios TIC.
- Los botones `Pedir soporte` y `Crear una solicitud` abren el formulario de soporte.
- El formulario solicita nombre, correo de contacto, institucion educativa, servicio relacionado y descripcion del requerimiento.
- Al continuar, se prepara un correo para `jonathan.cunuhay0041@utc.edu.ec` con los datos ingresados.
- El usuario debe revisar y enviar el correo desde su aplicacion de correo. El sitio no envia automaticamente ni cuenta con un backend.

## Ubicacion de los cambios en `index.html`

- Lineas 23-25 y 39-42: botones para abrir la solicitud.
- Lineas 57-104: ventana modal y formulario, incluidos los campos obligatorios.
- Lineas 106-112: confirmacion y enlace alternativo para abrir el correo.
- Lineas 115-149: apertura, cierre y comportamiento del formulario.
- Lineas 150-172: preparacion del correo y apertura de la aplicacion de correo. El destinatario esta definido en la linea 121.

Los numeros indican las lineas actuales de `index.html` y pueden cambiar si se edita el archivo.

## Tecnologias

- HTML5
- Tailwind CSS mediante CDN
- Font Awesome mediante CDN

## Uso

Abre el archivo `index.html` en un navegador web.
