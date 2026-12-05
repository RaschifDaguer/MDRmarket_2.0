# MDR Market en el servidor de la universidad

Todo el sistema corre en un solo servidor con Docker (ya no se usan Railway ni Aiven):
- la base de datos;
- la API;
- el panel de administración `/admin`;
- la app web `/app/`;
- la documentación `/docs/api`;
- las fotos, videos y documentos que suben los usuarios.

El servidor es Ubuntu, tiene 1 CPU y unos 4 GB de RAM libres, y es
**compartido con otros grupos**. Cómo identificarlo:
- máquina **CoproInv**, IP interna `192.168.46.112`;
- túnel de Cloudflare `489b791d-7044-47ad-b8e6-db2676e88eee` (`softwareii.sistemasunifranz.site`).

**Dónde está:** en la cuenta **`remoto1`**, carpeta **`/home/remoto1/mdrmarket`**
(el repositorio). La configuración del servidor está en `servidor/`. Se movió
ahí desde `remoto` el 12-nov-2026.

## Qué corre

| Contenedor | Qué hace | Puerto |
|---|---|---|
| `mdrmarket-db-1` | MySQL 8.4.13 con la base `mdrmarket_new` | ninguno (solo por dentro) |
| `mdrmarket-api-1` | API, panel, app web y documentación (imagen de `api/Dockerfile`) | `127.0.0.1:8090` |
| `mdrmarket-respaldo-1` | Respaldo diario de la base a las 04:00 de Bolivia; guarda 14 días en `servidor/respaldos/` | — |
| `mdrmarket-tunel-1` | Dirección pública `https://mdrmarket.sistemasunifranz.site` (perfil `tunel`) | — |
| `mdrmarket-tunel-temporal-1` | **Temporal:** dirección pública `*.trycloudflare.com` (perfil `temporal`, solo para pruebas) | — |

- **Lo permanente** queda en dos volúmenes de Docker y sobrevive a cada
  actualización:
  - `mdrmarket_mysql`: la base;
  - `mdrmarket_archivos`: fotos, videos, carnets y licencias.
- **Las claves** están en `servidor/.env`:
  - las crea `instalar.sh` al azar y no van a git;
  - la base no tiene ningún puerto abierto;
  - la API solo escucha en `127.0.0.1`, así que de afuera solo se llega por el
    túnel de Cloudflare.

## Entrar al servidor

En `~/.ssh/config` de la PC (requiere `cloudflared`):

```
Host ssh-software
  HostName softwareii.sistemasunifranz.site
  User remoto
  ProxyCommand cloudflared access ssh --hostname %h
```

Luego:
```
ssh ssh-software
sudo -i
cd /home/remoto1/mdrmarket/servidor
```

**Permisos:**
- La carpeta es de `remoto1`. Desde `remoto` no se puede abrir sin pasar
  antes a administrador con `sudo -i`, que pide la misma contraseña.
- Ya como administrador, los comandos de abajo funcionan con o sin el `sudo`
  de adelante.
- `remoto1` no está en el grupo `docker`. Si el administrador la agrega, desde
  esa cuenta ya no hace falta `sudo`.

## Dirección pública

- **Definitiva: `https://mdrmarket.sistemasunifranz.site`.** Tiene su propio
  túnel de Cloudflare, creado por quien administra `sistemasunifranz.site`, con
  el destino `HTTP` → `api:8080`. Corre como el servicio `tunel` del
  `docker-compose.yml`, así vuelve solo si el servidor se reinicia. Solo
  arranca donde `.env` tenga `COMPOSE_PROFILES=tunel`: en las PC del equipo,
  que usan este mismo archivo, no arranca.
  1. `servidor/.env` debe tener (el token lo da el administrador, **nunca** va a
     git ni a grupos de chat):

     ```
     CLOUDFLARE_TUNNEL_TOKEN=el-token-del-tunel
     COMPOSE_PROFILES=tunel
     APP_URL=https://mdrmarket.sistemasunifranz.site
     ```

  2. `sudo docker compose up -d` y revisar con `sudo docker compose ps` que
     `tunel` diga *running*.
  3. Si antes se levantó el túnel a mano con `docker run cloudflare/cloudflared …`,
     apagar ese contenedor (`sudo docker ps` para verlo y `sudo docker rm -f NOMBRE`):
     dos conectores con el mismo token se reparten las visitas.
  4. El APK se arma con `--dart-define=API_URL=https://mdrmarket.sistemasunifranz.site/api`.
     La app web no hace falta rearmarla: usa la API del mismo sitio desde donde se abre.

  **Si el servidor tiene `docker-compose.yml` cambiado a mano** (así estaba el
  30-nov-2026: `git status` lo muestra como ` M servidor/docker-compose.yml`),
  `actualizar.sh` no puede traer los cambios. Ese cambio ya está en el
  repositorio, así que se descarta y se actualiza:

  ```bash
  sudo -u remoto1 git -C /home/remoto1/mdrmarket checkout -- servidor/docker-compose.yml
  grep -q '^COMPOSE_PROFILES=' .env || printf '\nCOMPOSE_PROFILES=tunel\n' | sudo tee -a .env
  sudo ./actualizar.sh
  ```

  El túnel se reinicia unos segundos. Sin la línea `COMPOSE_PROFILES`, el
  contenedor viejo sigue corriendo como estaba (la página no se cae), pero las
  actualizaciones ya no lo tocan.

  Si el token se compartió por chat, conviene pedir al administrador que lo
  regenere en Cloudflare y cambiarlo en `.env`.

  **Error 1033 de Cloudflare** = no hay ningún `cloudflared` conectado. Revisar
  `sudo docker compose ps` (túnel de la app) y `sudo systemctl status cloudflared`
  (túnel de SSH, lo maneja el administrador).
- **Temporal** (para probar o mostrar, sin pedir nada a nadie):
  - Encender: `sudo docker compose --profile temporal up -d tunel-temporal`.
  - Apagar: `sudo docker compose --profile temporal rm -sf tunel-temporal`.
  - Ver la dirección: `sudo ./direccion_temporal.sh`.
  - Cambia cada vez que el servidor se reinicia, así que no sirve para el APK.

## Tareas comunes

| Para… | Comando (en `/home/remoto1/mdrmarket/servidor`) |
|---|---|
| Ver el estado | `sudo docker compose ps` y `curl -s http://127.0.0.1:8090/api` |
| Ver errores de la API | `sudo docker compose logs --tail 100 api` |
| Actualizar a lo último de GitHub | `sudo ./actualizar.sh` (no toca la base ni los archivos) |
| Respaldar ahora | `sudo docker compose exec respaldo bash /respaldo.sh ahora` |
| Bajar un respaldo a la PC | Copiarlo primero a un lugar que se pueda leer (ej. `sudo cp respaldos/ARCHIVO /tmp/ && sudo chmod 644 /tmp/ARCHIVO`), bajarlo con `scp ssh-software:/tmp/ARCHIVO .` y después borrarlo de `/tmp` |
| Restaurar un respaldo | `sudo ./importar_base.sh respaldos/ARCHIVO.sql.gz` (**reemplaza** la base) |
| Consola de MySQL | `sudo docker compose exec db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" mdrmarket_new'` |
| Reiniciar la verificación en dos pasos de un admin | En la consola: `UPDATE usuario SET app_authentication_secret = NULL, app_authentication_recovery_codes = NULL WHERE email = '…';` |

## Datos que vinieron de Railway y Aiven

Los datos reales se pasaron desde Aiven (base) y Railway (fotos). Esos pasos
ya no hacen falta; quedan en el historial de git (script
`copiar_fotos_de_railway.sh`, quitado el 16-nov-2026). La `APP_KEY` de
`.env` es la misma de entonces: con ella se cifró la verificación en dos pasos
del panel, así que **no hay que cambiarla** (con otra clave, los admins
tendrían que configurarla de nuevo).

## Cuidados

- **El servidor es compartido:**
  - no tocar los contenedores ni las carpetas de otros grupos;
  - no usar los puertos 80, 3306, 5173 ni 8081, que son de ellos.
- **Tamaño de los archivos.** Cloudflare deja pasar hasta 100 MB por
  solicitud, por eso la multimedia llega hasta 90 MB por archivo y 300 MB por
  usuario. Se cambia con `MULTIMEDIA_MAX_MB` y `MULTIMEDIA_CUOTA_MB` en `.env`.
- **Espacio libre.** Si al disco le quedan menos de 3 GB, la API deja de
  aceptar archivos.
- **Respaldos fuera del servidor.** Los respaldos están en el mismo disco y
  solo tienen la base: las fotos, carnets y licencias (volumen
  `mdrmarket_archivos`) no se respaldan solos. Bajar cada semana a la PC una
  copia de la base y de los archivos:

  ```bash
  sudo docker run --rm -v mdrmarket_archivos:/datos -v /tmp:/salida alpine \
    tar czf /salida/archivos_$(date +%F).tar.gz -C /datos .
  ```

  y después `scp ssh-software:/tmp/archivos_FECHA.tar.gz .` (borrarlo de `/tmp`
  al terminar). Los respaldos tienen datos personales: guardarlos en un lugar
  privado.

## Correo (recuperar contraseña)

La API manda el código para recuperar la contraseña por correo (SMTP). No hace
falta la API de Gmail ni Google Cloud: basta una cuenta de correo del proyecto.

**Con Gmail** (lo más simple, hasta unos 500 correos al día):
1. Crear una cuenta Gmail solo para el proyecto (no usar una personal).
2. Activar la verificación en dos pasos en esa cuenta.
3. En la cuenta de Google → Seguridad → **Contraseñas de aplicaciones**, crear
   una para "MDR Market" (son 16 letras).
4. En `servidor/.env` agregar:

   ```
   MAIL_MAILER=smtp
   MAIL_HOST=smtp.gmail.com
   MAIL_PORT=587
   MAIL_USERNAME=cuenta-del-proyecto@gmail.com
   MAIL_PASSWORD=la-contraseña-de-aplicación
   MAIL_FROM_ADDRESS=cuenta-del-proyecto@gmail.com
   ```

5. `sudo docker compose up -d api`.

Para probar que el servidor puede enviar (la red de la universidad podría
bloquear el puerto 587):

```bash
sudo docker compose exec api php artisan tinker --execute="Mail::raw('Prueba de MDR Market', fn (\$m) => \$m->to('tu-correo@ejemplo.com')->subject('Prueba'));"
```

Si da *Connection timed out*, el puerto está bloqueado: usar un servicio que
envía por HTTPS (Brevo o Resend) en vez de SMTP.

Sin estos datos, `MAIL_MAILER` queda en `log`: la API funciona igual, pero los
correos no salen (solo se anotan en el registro).

## Notificaciones push

Cada aviso de la app (pedido nuevo, en camino, entregado…) también llega como
notificación al celular o la compu, aunque la app esté cerrada. Funciona en la
app web: Chrome o Edge en la compu, Chrome en Android y el iPhone con la app
agregada a la pantalla de inicio (iOS 16.4 o más nuevo). No hace falta cuenta
de Google ni de Apple: el servidor usa sus propias claves (VAPID).

Para activarlas (una sola vez; la base va antes que el código):

1. Aplicar `base_de_datos/cambios/2026-12-05_notificaciones_push_web.sql`
   (ver `base_de_datos/cambios/README.md`) y `sudo ./actualizar.sh`.
2. Crear las claves:

   ```bash
   sudo docker compose exec api php artisan push:claves
   ```

3. Copiar las dos líneas que muestra (`VAPID_PUBLIC_KEY=...` y
   `VAPID_PRIVATE_KEY=...`) al final de `servidor/.env`.
4. `sudo docker compose up -d api`.

Para comprobarlo: en la app, **Cuenta → Avisos en este dispositivo** tiene que
aparecer (si no aparece, la API no tiene las claves).

- **No cambiar las claves después:** los navegadores que ya las activaron dejan
  de recibir hasta que la persona abra la app (ahí se renuevan solas).
- La clave privada es secreta, como las demás de `servidor/.env`.
- Los avisos salen por una cola que corre sola dentro del contenedor de la API
  (`queue:work`, ver `api/docker/entrypoint.sh`).
