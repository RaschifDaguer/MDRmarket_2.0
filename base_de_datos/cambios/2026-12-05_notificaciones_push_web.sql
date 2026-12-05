-- Notificaciones push en el navegador (Web Push): la app web, el celular con
-- Chrome y el iPhone con la app agregada a la pantalla de inicio.
-- La tabla `dispositivo` ya existía para los tokens de FCM (Android) pero no
-- se usaba. Para Web Push el "token" es la dirección (endpoint) que da el
-- navegador, más larga, y hacen falta las dos claves con las que se cifra
-- cada aviso (p256dh y auth). En Android con FCM esas dos quedan vacías.
ALTER TABLE dispositivo
  MODIFY COLUMN token VARCHAR(500) NOT NULL COMMENT 'Token de FCM o dirección (endpoint) de Web Push',
  ADD COLUMN clave_p256dh VARCHAR(100) NULL COMMENT 'Web Push: clave pública del navegador' AFTER plataforma,
  ADD COLUMN clave_auth   VARCHAR(50)  NULL COMMENT 'Web Push: secreto de autenticación' AFTER clave_p256dh,
  ADD COLUMN navegador    VARCHAR(120) NULL COMMENT 'Para que el usuario reconozca el aparato (ej. Chrome en Android)' AFTER clave_auth;
