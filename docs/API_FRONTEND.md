# API para el frontend

Qué manda y qué recibe la app en cada pantalla. Sirve para maquetar con
**datos de prueba** las pantallas cuya ruta de la API todavía no existe, sin
trabajar a ciegas.

- **Parte 1:** cuenta, perfil, registro del negocio y del repartidor.
- **Parte 2:** catálogo, pedidos y todo lo del comerciante (también funcionan).
- **Parte 3:** lo que todavía **falta** (rastreo en el mapa): datos propuestos
  para maquetar.

> **Referencia completa y siempre al día:** `/docs/api` en la API (la genera
> Scramble leyendo el código). Este documento explica *cómo usarla* desde la app.

Ver también: [diagrama de la base](DIAGRAMA_BD.md) · [hoja de ruta](HOJA_DE_RUTA.md).

---

## Conexión

| | |
|---|---|
| **URL base (internet)** | `https://api-mdrmarket-production.up.railway.app/api` |
| **URL base (tu PC)** | `http://localhost:8001/api` (Chrome) · `http://10.0.2.2:8001/api` (emulador) |
| **Cabeceras** | `Accept: application/json` · `Content-Type: application/json` |
| **Sesión** | `Authorization: Bearer <token>`. La app ya lo agrega sola (`app/lib/core/network/api_client.dart`) |
| **Fechas** | En UTC, formato ISO 8601 |
| **Dinero** | Bolivianos (Bs), con 2 decimales, enviados como texto: `"185.00"` |

En la app, la URL se elige con `--dart-define=API_URL=...` (ver `app/lib/core/config/env.dart`).

### Formato de los errores

Siempre JSON y en español. La app los convierte en `ApiException`
(`app/lib/core/network/api_exception.dart`): `e.mensaje` para el mensaje general
y `e.errorDe('campo')` para mostrarlo debajo de cada campo.

| Código | Cuándo | Ejemplo |
|---|---|---|
| **422** | Datos inválidos o regla del negocio | `{"message":"El campo apellido es obligatorio.","errors":{"apellido":["El campo apellido es obligatorio."]}}` |
| **422** | Regla de la base (trigger) | `{"message":"Stock insuficiente"}` |
| **401** | Sin sesión o token vencido | `{"message":"Tu sesión expiró o no iniciaste sesión."}` |
| **403** | Cuenta desactivada o bloqueada | `{"message":"Tu cuenta está bloqueada por una sanción."}` |
| **500** | Error del servidor | `{"message":"Server Error"}` → **reportar como bug** |

---

## Parte 1 — Rutas que ya funcionan ✅

### `POST /auth/registro`
```json
{
  "nombre": "Lucía",
  "apellido": "Rojas",
  "email": "lucia@correo.com",
  "password": "Secreta123",
  "password_confirmation": "Secreta123",
  "ci_numero": "9876543",
  "ci_complemento": "1A",
  "ci_expedido": "SC",
  "telefono": "70012345",
  "dispositivo": "app-flutter"
}
```
- Obligatorios: `nombre`, `apellido`, `email`, `password`, `password_confirmation`, `ci_numero`.
- Contraseña: mínimo 8, con mayúscula, minúscula y número; las dos deben coincidir.
- `ci_expedido`: `SC`, `LP`, `CB`, `OR`, `PT`, `CH`, `TJ`, `BE`, `PD`.

**Respuesta 201** (igual a la del login):
```json
{
  "token": "12|aBcD...",
  "usuario": {
    "id": 11,
    "nombre": "Lucía",
    "apellido": "Rojas",
    "email": "lucia@correo.com",
    "telefono": "70012345",
    "ci_numero": "9876543",
    "ci_complemento": "1A",
    "ci_expedido": "SC",
    "foto_perfil_url": null,
    "rol_activo": "cliente",
    "es_admin": false,
    "vistas": ["cliente"],
    "puede_cambiar_vista": false,
    "roles": {
      "cliente": { "activo": true },
      "repartidor": null,
      "comerciante": null
    }
  }
}
```

### `POST /auth/login`
```json
{ "email": "lucia@correo.com", "password": "Secreta123", "dispositivo": "app-flutter" }
```
Respuesta **200** con `token` + `usuario` (mismo formato). Contraseña mala → **422**
`"Correo o contraseña incorrectos."`.

### `POST /auth/logout` 🔒
Respuesta **200** `{"message":"Sesión cerrada."}`. El token deja de servir.

### `GET /me` 🔒
Devuelve el objeto `usuario` (sin `token`). La app lo llama al abrirse para
saber si hay sesión.

**Campos que importan al frontend:**

| Campo | Para qué |
|---|---|
| `vistas` | Vistas que puede abrir: `cliente` siempre; `repartidor` y `comerciante` si los tiene |
| `puede_cambiar_vista` | `true` solo si tiene más de una vista → mostrar el botón ⇄ |
| `rol_activo` | Última vista elegida → en cuál abrir la app |
| `roles.repartidor.estado` | `pendiente`, `aprobado`, `rechazado`, `suspendido` → mostrar "Solicitud en revisión" si no está aprobado |
| `roles.*.sancionado` | Mostrar aviso si tiene una sanción vigente |
| `fecha_nacimiento` | `"aaaa-mm-dd"` o `null`. Hace falta (mayor de 18) para ser repartidor o registrar un negocio |

### `PUT /me/vista` 🔒
```json
{ "vista": "repartidor" }
```
Respuesta **200** con el `usuario` actualizado. Si no tiene esa vista → **422**
`"No tienes acceso a esa vista."`.

### `PUT /me` 🔒
Completa datos personales; solo se mandan los campos que cambian
(`nombre`, `apellido`, `telefono`, `ci_numero`, `ci_complemento`, `ci_expedido`, `fecha_nacimiento`).
```json
{ "apellido": "Suárez", "ci_numero": "7654321" }
```
Respuesta **200** con el `usuario` actualizado. CI repetido → **422** en `ci_numero`.

**`fecha_nacimiento`** (`"aaaa-mm-dd"`, después de 1900 y antes de hoy) se escribe **una sola vez**:
si ya tiene una y manda otra distinta → **422** en `fecha_nacimiento`
*"Tu fecha de nacimiento ya está registrada. Para corregirla, escríbenos."*
(mandar la misma no da error). Fecha inválida → **422** *"Esa fecha de nacimiento no es válida."*.

### Cuenta: contraseña y eliminar 🔒

La app no tiene enlaces profundos, así que recuperar la contraseña usa un
**código de 6 dígitos** que llega al correo (vale 15 minutos).

#### `POST /auth/recuperar`
```json
{ "email": "lucia@correo.com" }
```
Siempre **200** con el mismo mensaje, exista o no la cuenta:
`{"message":"Si el correo está registrado, te enviamos un código para cambiar tu contraseña."}`.
Límite: 3 por minuto y 10 por día (**429** si se pasa).

#### `POST /auth/restablecer`
```json
{ "email": "lucia@correo.com", "codigo": "483920", "password": "Nueva12345", "password_confirmation": "Nueva12345" }
```
Respuesta **200** `{"message":"Listo, cambiamos tu contraseña. Inicia sesión con la nueva."}`
y se cierran todas las sesiones: la app lleva al usuario al login. La contraseña
sigue las mismas reglas que el registro. Código malo o vencido → **422** en
`codigo` (`"El código no es válido o ya venció."`). A los 5 códigos malos el
código se invalida (`"Te equivocaste demasiadas veces. Pide un código nuevo."`)
y hay que pedir otro.

#### `PUT /me/password` 🔒
```json
{ "password_actual": "Secreta123", "password": "Nueva12345", "password_confirmation": "Nueva12345" }
```
Respuesta **200** `{"message":"Contraseña cambiada."}`. Las demás sesiones se
cierran; la de este dispositivo sigue abierta. Contraseña actual mala → **422**
en `password_actual`; la nueva igual a la actual → **422** en `password`.

#### `DELETE /me` 🔒 — Eliminar mi cuenta
```json
{ "password": "Secreta123" }
```
Respuesta **200** `{"message":"Tu cuenta fue eliminada."}` y el token deja de servir
(la app vuelve a la pantalla de inicio). Contraseña mala → **422** en `password`.
Si tiene pedidos en curso (como cliente, como dueño de un negocio o como
repartidor) → **422** en `cuenta` con el motivo en español; también si tiene una
sanción vigente. Se borran sus datos personales, documentos, direcciones y
archivos; sus negocios salen del catálogo; los pedidos y reseñas quedan a nombre
de una cuenta anónima. Hay una página web con lo mismo en `/eliminar-cuenta`
(para Google Play).

### `GET /me/faltantes/{rol}` 🔒
`rol`: `repartidor` o `comerciante`. Sale de `sp_datos_faltantes`. Lista vacía = completo.
```json
{
  "rol": "comerciante",
  "completo": false,
  "faltantes": [
    { "codigo": "negocio", "tipo": "dato", "documento": null,
      "texto": "Registrar tu negocio", "negocio_id": null, "vehiculo_id": null },
    { "codigo": "documento.ci_anverso", "tipo": "documento", "documento": "ci_anverso",
      "texto": "Foto: Carnet de identidad (anverso)", "negocio_id": null, "vehiculo_id": null }
  ]
}
```
- `tipo: "documento"` → mostrar botón **Subir** (`POST /documentos` con `tipo` = `documento`).
  Cada documento trae `pide_vencimiento` (bool): si es `true`, la pantalla de subida pide
  **"Vence el"** y manda `vence_en` (ver `POST /documentos`).
- **Documento vencido:** un documento aprobado cuya fecha ya pasó vuelve a aparecer aquí,
  con `"vencido": true` y el texto `"Foto: Licencia de conducir (venció el 12/11/2026)"`
  (con el mismo `vehiculo_id` / `negocio_id` de siempre). Se sube uno nuevo con `POST /documentos`.
  Si ya subió el nuevo y está en revisión, deja de aparecer. Los demás documentos traen `"vencido": false`.
- `codigo: "apellido"` o `"ci_numero"` → pedir el dato y guardarlo con `PUT /me`.
- `codigo: "fecha_nacimiento"` (`tipo: "dato"`, texto *"Tu fecha de nacimiento"*): solo para
  `repartidor` y `comerciante`, mientras no la tengan → pedir la fecha y guardarla con `PUT /me`.

### `GET /categorias`
Rubros principales con sus subcategorías (no pide sesión):
```json
[
  { "id": 2, "nombre": "Salud y Belleza", "icono": "💊",
    "subcategorias": [
      { "id": 201, "nombre": "Farmacia y medicamentos", "icono": "💊" },
      { "id": 203, "nombre": "Cosmética y cuidado de la piel", "icono": "💄" }
    ] }
]
```
Son 12 principales y 49 subcategorías (id de subcategoría = id del padre × 100 + n).

### `POST /negocios` 🔒 — Registrar mi negocio
Se manda como **`multipart/form-data`** (lleva la foto):

| Campo | | Notas |
|---|---|---|
| `nombre` | obligatorio | máx. 150 |
| `categoria_id` | obligatorio | una categoría **principal** (no subcategoría) |
| `direccion` | obligatorio | |
| `latitud`, `longitud` | obligatorios | del mapa o del GPS; deben estar del centro al 10mo anillo |
| `foto` | obligatorio | jpg, png o webp, hasta 5 MB |
| `descripcion`, `telefono`, `referencia`, `nit`, `razon_social` | opcionales | `nit` no se puede repetir |

Respuesta **201** (el mismo formato que `GET /negocios`):
```json
{
  "id": 5,
  "nombre": "Tienda Marta",
  "descripcion": null,
  "categoria": { "id": 1, "nombre": "Alimentos y Bebidas", "icono": "🍔" },
  "telefono": "70012345",
  "nit": null,
  "razon_social": null,
  "direccion": "Av. Busch 1234",
  "referencia": null,
  "latitud": -17.78373,
  "longitud": -63.18214,
  "logo_url": "http://localhost:8001/api/archivos/negocios/abc123.png",
  "abierto": true,
  "estado_verificacion": "pendiente",
  "rating_promedio": null,
  "total_resenas": 0,
  "created_at": "2026-10-09T15:35:58.000000Z"
}
```
- Fuera de cobertura → **422** en `latitud`: *"La ubicación está fuera de la zona de cobertura (del centro al 10mo anillo)."*
- Edad: hay que tener **18 años o más**. Sin fecha de nacimiento → **422** en `fecha_nacimiento`
  *"Escribe tu fecha de nacimiento."* (guardarla antes con `PUT /me`); menor de 18 →
  *"Para registrar un negocio tienes que tener 18 años o más."*
- Al crearlo, el usuario ya tiene la vista `comerciante` (`GET /me`).
- `estado_verificacion`: `pendiente` (En revisión), `aprobado` (Activo), `rechazado`, `suspendido`. Lo cambia un administrador.

### `GET /negocios` 🔒
Lista de mis negocios (más reciente primero), con el formato de arriba.

### `POST /documentos` 🔒
**`multipart/form-data`**: `tipo` (ej. `ci_anverso`, `ci_reverso`, `foto_rostro`, `licencia_conducir`),
`archivo` (jpg, png, webp o pdf, hasta 5 MB) y, si corresponde, `negocio_id` o `vehiculo_id`.
Si ya había uno **pendiente** del mismo tipo, lo reemplaza. Respuesta **201**:
```json
{ "id": 1, "tipo": "ci_anverso", "nombre": "Carnet de identidad (anverso)",
  "estado": "pendiente", "observacion": null, "negocio_id": null, "vehiculo_id": null,
  "vence_en": null, "vencido": false, "vence_pronto": false,
  "created_at": "2026-10-09T15:36:01.000000Z" }
```
Los documentos son **privados**: no tienen URL pública.

**`vence_en`** (`aaaa-mm-dd`): hasta cuándo vale el documento. Es **obligatorio** en los tipos
con `pide_vencimiento: true` (licencia de conducir, SOAT, autorización de alcohol,
licencia de funcionamiento, resolución del SEDES) y se ignora en los demás.
Tiene que ser **después de hoy** y de máximo **15 años** adelante. Errores **422** en `vence_en`:

| Caso | Mensaje |
|---|---|
| No lo mandó | *Escribe hasta cuándo vale el documento.* |
| Fecha de hoy o pasada | *Ese documento ya venció: sube uno vigente.* |
| Más de 15 años | *Revisa la fecha de vencimiento: no puede ser dentro de más de 15 años.* |
| Formato distinto | *Escribe la fecha de vencimiento así: aaaa-mm-dd.* |

Al subir de nuevo un documento, la fecha y los avisos de vencimiento empiezan de cero.

`foto_rostro` es una **selfie** que se pide a repartidores y comerciantes: el
administrador la compara con la foto del carnet. La app la toma con la cámara
delantera (`SelectorFoto(selfie: true)`), no desde la galería. En el panel, el
carnet (los dos lados) y la selfie de una persona se revisan como una sola solicitud.

### `GET /documentos` 🔒
Mis documentos con su `estado` (`pendiente`, `aprobado`, `rechazado`) y `observacion`.
Cada uno trae además:

| Campo | Para qué |
|---|---|
| `vence_en` | `"aaaa-mm-dd"` o `null` (el documento no vence) |
| `vencido` | `true` si la fecha ya pasó (el mismo día todavía vale) → mostrar "Vencido" y botón para subir el nuevo |
| `vence_pronto` | `true` si vence dentro de los próximos 15 días (`dias_aviso_vencimiento` en `configuracion`) → mostrar "Vence pronto" |

**Aviso automático.** Cada día a las 8:00 (hora de Bolivia) corre `php artisan documentos:vencimientos`:
avisa una sola vez cuando a un documento aprobado le quedan 15 días o menos
(`notificacion` tipo `documento_por_vencer`: *"Tu licencia de conducir vence el 12/12/2026"*) y otra
cuando ya venció (`documento_vencido`). Si un repartidor sigue en línea con un documento vencido,
lo pone **fuera de línea** y se lo dice en el aviso.

### `GET /archivos/{ruta}`
Devuelve una foto o archivo multimedia público (logo del negocio, productos,
videos de `/multimedia`). No hace falta armar esta URL: la API ya la manda
completa (`logo_url`, `url`). Responde por partes (`Range`): un video se puede
adelantar sin descargarlo entero.

### Multimedia: fotos, videos, audios y PDF 🔒
Archivos de cada usuario, para usarlos donde la app los necesite (ej. un video
de un producto). Son **públicos para quien tenga la URL**, que lleva un nombre
al azar imposible de adivinar; para documentos privados (carnet, licencia) se
usa `POST /documentos`.

- **`POST /multimedia`** — **`multipart/form-data`** con `archivo`. Formatos:
  - fotos: jpg, png, webp, gif, heic, avif, bmp, tiff;
  - videos: mp4, mov, webm, 3gp, mkv, avi, mpeg;
  - audios: mp3, m4a, aac, wav, ogg, opus, amr, flac;
  - documentos: pdf.

  Hasta **90 MB** por archivo y **300 MB** por usuario. Respuesta **201**:
  ```json
  { "data": { "nombre": "Xk3…40 letras….mp4", "tipo": "video",
      "url": "https://…/api/archivos/multimedia/u12/Xk3….mp4",
      "tamano_bytes": 5242880, "fecha": "2026-11-11T15:00:00+00:00" } }
  ```
  - El formato se reconoce por el **contenido**, no por el nombre: un programa renombrado a `.mp4` se rechaza (**422**).
  - HTML, SVG y programas nunca se aceptan.
  - **422** también si se pasa del tamaño o de la cuota.
  - **507** si el disco del servidor se está llenando.
  - Usa el límite de subidas: 15 por minuto y 200 por día.
- **`GET /multimedia`** — mis archivos (el más nuevo primero), con
  `usado_mb`, `cuota_mb`, `max_mb` y la lista de `formatos` aceptados.
- **`DELETE /multimedia/{nombre}`** — borra uno de los míos. Si es de otro o no existe: **404**.

Las direcciones de entrega (texto + GPS) se guardan con `/direcciones` (más abajo).

### Registro de repartidor 🔒 (módulo 4b)

Orden en la app: `GET /tipos-vehiculo` → `POST /repartidor` → `POST /vehiculos`
→ `GET /me/faltantes/repartidor` → subir cada foto con `POST /documentos`.

#### `GET /tipos-vehiculo` 🔒
Para elegir el vehículo y saber qué campos mostrar:
```json
[
  { "id": 1, "codigo": "moto", "nombre": "Moto",
    "requiere_placa": true, "requiere_ruat": true, "requiere_licencia": true,
    "categoria": { "id": 1, "codigo": "liviano", "nombre": "Liviano",
                   "descripcion": "Motos y bicicletas: paquetes chicos y comida", "capacidad_kg_max": 20 } },
  { "id": 2, "codigo": "bicicleta", "nombre": "Bicicleta",
    "requiere_placa": false, "requiere_ruat": false, "requiere_licencia": false,
    "categoria": { "id": 1, "codigo": "liviano", "…": "…" } }
]
```
Son 5: moto y bicicleta (liviano), auto y camioneta (mediano), camión (grande).
Si `requiere_placa` o `requiere_ruat` es `false`, no mostrar esos campos.

#### `POST /repartidor` 🔒
Sin datos. Crea el perfil de repartidor **en revisión**. Respuesta **201**:
```json
{ "usuario_id": 11, "estado_verificacion": "pendiente", "disponible": false,
  "rating_promedio": null, "total_entregas": 0, "vehiculos": [],
  "created_at": "2026-10-30T15:00:00.000000Z" }
```
- Desde ese momento `GET /me` trae la vista `repartidor` y `roles.repartidor.estado: "pendiente"`.
- **Si lo habían rechazado**, sirve para **volver a enviar** la solicitud: responde **200**
  y él y su vehículo quedan otra vez `pendiente`. Los documentos rechazados vuelven a
  aparecer en los faltantes para subirlos de nuevo.
- Si está pendiente, aprobado o suspendido → **422** `{"message":"Ya estás registrado como repartidor."}`.
- Edad: hay que tener **18 años o más**. Sin fecha de nacimiento → **422** en `fecha_nacimiento`
  *"Escribe tu fecha de nacimiento."* (guardarla antes con `PUT /me`); menor de 18 →
  *"Para ser repartidor tienes que tener 18 años o más."* Quien ya es repartidor no se bloquea; la
  app le pide la fecha en `GET /me/faltantes/repartidor`.

#### `GET /repartidor` 🔒
Mi perfil (mismo formato que arriba) con el vehículo y, si lo rechazaron, el motivo:
```json
{ "usuario_id": 11, "estado_verificacion": "rechazado", "motivo_rechazo": "La placa no coincide con la foto",
  "vehiculos": [ { "id": 4, "tipo": { "codigo": "moto", "…": "…" }, "placa": "4321-XYZ", "estado_verificacion": "rechazado", "…": "…" } ],
  "…": "…" }
```
`motivo_rechazo` es `null` si no está rechazado. Si todavía no es repartidor → **404**
*"Todavía no te registraste como repartidor."*

#### `POST /vehiculos` 🔒
JSON (no lleva fotos; las fotos van después con `POST /documentos`):
```json
{ "tipo_vehiculo_id": 1, "placa": "4321-XYZ", "ruat": "R-778899",
  "marca": "Honda", "modelo": "XR150", "color": "Rojo", "anio": 2022 }
```
- Obligatorio: `tipo_vehiculo_id`. `placa` y `ruat` solo si el tipo los pide (la bicicleta no).
- El resto es opcional. `anio` entre 1950 y el año que viene.
- La placa se guarda en mayúsculas y **no se puede repetir** → **422** en `placa`: *"Esa placa ya está registrada."*
- Sin placa o RUAT cuando el tipo los pide → **422** en `placa` / `ruat`.
- Si todavía no hizo `POST /repartidor` → **422** `{"message":"Primero regístrate como repartidor."}`.
- **Por ahora, un solo vehículo en uso:** si ya tiene uno → **422** `{"message":"Ya tienes un vehículo registrado."}`.
- El vehículo siempre queda a nombre de quien tiene la sesión.

Respuesta **201**:
```json
{ "id": 4, "tipo": { "id": 1, "codigo": "moto", "nombre": "Moto" },
  "placa": "4321-XYZ", "ruat": "R-778899", "marca": "Honda", "modelo": "XR150",
  "color": "Rojo", "anio": 2022, "en_uso": true, "estado_verificacion": "pendiente",
  "created_at": "2026-10-30T15:01:00.000000Z" }
```

#### Lo que falta subir
Después del vehículo, `GET /me/faltantes/repartidor` pide las fotos. Con moto:

| `codigo` | `documento` | `vehiculo_id` |
|---|---|---|
| `documento.ci_anverso`, `documento.ci_reverso` | `ci_anverso`, `ci_reverso` | `null` |
| `documento.foto_rostro` (selfie) | `foto_rostro` | `null` |
| `documento.licencia_conducir` | `licencia_conducir` | `null` |
| `documento.foto_vehiculo:vehiculo4` | `foto_vehiculo` | `4` |
| `documento.foto_placa:vehiculo4` | `foto_placa` | `4` |
| `documento.ruat:vehiculo4` | `ruat` | `4` |

Con bicicleta solo: carnet (los dos lados), selfie y `foto_vehiculo`.

Para cada uno: `POST /documentos` con `tipo` = `documento` y, si no es `null`,
el mismo `vehiculo_id`. Al subir todo, `completo: true`. Con el `vehiculo_id`
de otra persona → **422** *"Este documento debe ir ligado a un vehículo tuyo"*.

Un administrador aprueba o rechaza (con motivo) al repartidor y su vehículo en
`/admin` → Aprobaciones → Repartidores; se le deja un aviso (`repartidor_aprobado`
o `repartidor_rechazado`). Si lo rechazan, la vista `repartidor` desaparece de `vistas`
(`roles.repartidor.estado` sigue diciendo `rechazado`): la app lo invita a ver el
motivo (`GET /repartidor`) y volver a enviar (`POST /repartidor`).

---

## Parte 2 — Catálogo, pedidos y comerciante ✅

### Catálogo (no pide sesión)

`GET /productos?categoria=2&subcategoria=203&negocio=4&q=crema&ofertas=1&orden=precio&page=1`
— todos los filtros son opcionales. `orden`: `populares` (por defecto), `recientes`,
`precio`, `precio_desc`, `rating`. Viene de a 20, con `data` y `meta`
(`current_page`, `last_page`). Solo muestra negocios **aprobados** y sin sanción.

```json
{
  "data": [{
    "id": 21,
    "nombre": "Crema Hidratante Facial 50 g",
    "descripcion": "Hidratación con ácido hialurónico.",
    "precio": "28.00",
    "precio_final": "22.40",
    "en_oferta": true,
    "descuento_pct": 20,
    "stock": 45,
    "rating_promedio": 4.5,
    "total_resenas": 2,
    "total_vendidos": 7,
    "imagen_url": "https://…",
    "categoria": { "id": 203, "nombre": "Cosmética y cuidado de la piel", "icono": "💄" },
    "categoria_principal": { "id": 2, "nombre": "Salud y Belleza" },
    "negocio": { "id": 4, "nombre": "FarmaSuper", "logo_url": "https://…", "rating_promedio": null, "abierto": true }
  }],
  "meta": { "current_page": 1, "last_page": 2 }
}
```
- Con `en_oferta: true`: `precio` tachado, `precio_final` grande y la etiqueta `-{descuento_pct}%`.
- **Stock:**
  - `stock: 0` = **agotado**. El producto **se sigue mostrando** con la etiqueta "Agotado", pero no se puede pedir (**422** "«…» se agotó.").
  - `stock: null` solo queda en productos antiguos: se toma como "siempre disponible".
- `rating_promedio: null` = todavía sin reseñas ("Nuevo").

`GET /productos/{id}` — lo mismo más `imagenes` (lista de URLs), `resenas`
(las últimas 20) y en `negocio`: `pedido_minimo` y `tiempo_preparacion_min`.
404 si ya no está disponible.

`GET /tiendas?categoria=1&q=pollo` — negocios aprobados (abiertos primero), de a 20.
`GET /tiendas/{id}` — datos del negocio, `horarios`, `productos` y `resenas`.

Reseña (en `resenas` de producto o tienda):
```json
{ "id": 9, "tipo": "negocio", "estrellas": 5, "comentario": "¡Muy rico!", "autor": "Lucía R.",
  "respuesta": "¡Gracias!", "respondido_en": "…", "created_at": "…", "updated_at": "…" }
```

### Direcciones del cliente 🔒

`GET /direcciones` (la predeterminada primero) · `POST /direcciones` ·
`PUT /direcciones/{id}` · `DELETE /direcciones/{id}`

```json
{ "etiqueta": "Casa", "direccion": "Calle Libertad 123", "referencia": "Portón negro",
  "latitud": -17.7895, "longitud": -63.1803, "predeterminada": true }
```
La primera que se guarda queda como predeterminada. Fuera del 10mo anillo → **422** en `latitud`.

### Favoritos 🔒

Tiendas y productos que el usuario guarda con el corazón.

`GET /favoritos` — lo que guardó, **el último primero**. Cada tienda viene igual
que en `GET /tiendas` y cada producto igual que en `GET /productos` (sirven las
mismas tarjetas):
```json
{
  "tiendas": [{ "id": 4, "nombre": "FarmaSuper", "abierto": true, "total_productos": 12, "…": "…" }],
  "productos": [{ "id": 21, "nombre": "Crema Hidratante Facial 50 g", "precio_final": "22.40", "…": "…" }]
}
```
Solo salen los que el catálogo deja ver. Si una tienda queda suspendida o un
producto deja de venderse, no aparece en la lista, pero **vuelve solo** cuando
se habilita otra vez (no hay que guardarlo de nuevo).

Guardar y quitar (los dos responden `{ "tipo": "tienda", "id": 4, "favorito": true }`, o `false` al quitar):
- `PUT /favoritos/tiendas/{id}` · `DELETE /favoritos/tiendas/{id}`
- `PUT /favoritos/productos/{id}` · `DELETE /favoritos/productos/{id}`

Guardar algo que ya estaba (o quitar algo que no estaba) no da error. Si la
tienda o el producto no está en el catálogo → **404** ("Este negocio no está
disponible." / "Este producto ya no está disponible."). Máximo **100 tiendas y
100 productos** por usuario: el siguiente da **422** en `tienda` o `producto`.

### Link propio de cada tienda

Cada tienda tiene su dirección para compartir, `https://…/t/{slug}` (ej.
`/t/pollos-marta`). El `slug` se arma solo con el nombre de la tienda la primera
vez que el dueño abre "Tu link".

- `GET /t/{slug}` (página web, sin sesión): vista previa para WhatsApp y redes
  (`og:title`, `og:description`, `og:image` con el logo) y redirige a la app en
  `/app/?tienda={id}`. La app abre esa tienda encima del inicio (después de
  entrar, si no había sesión) y llama a `POST /tiendas/{id}/llegada-link`.
- `GET /t/{slug}/afiche` (página web): afiche para imprimir con el QR del link.
- Si la tienda no está en el catálogo (sin aprobar, suspendida o el link ya no
  existe) las dos páginas responden **404** con "Esta tienda no está disponible".

`POST /tiendas/{id}/llegada-link` 🔒 — el cliente entró por el link (o el afiche):
`{ "tienda_id": 3, "dias": 30 }`. Durante `dias` días desde la última llegada, sus
pedidos **a esa tienda** se guardan con `origen: "link_tienda"` y pagan la
comisión del link (`comision_link_propio_pct`, 0 % por defecto) en vez de la
normal. Al dueño de la tienda no se le anota. Tienda fuera del catálogo → **404**.

`GET /negocios/{id}/link` 🔒 (solo el dueño):
```json
{
  "slug": "pollos-marta",
  "url": "https://…/t/pollos-marta",
  "url_afiche": "https://…/t/pollos-marta/afiche",
  "disponible": true,
  "comision_pct": 8,
  "comision_link_pct": 0,
  "dias": 30,
  "este_mes": { "pedidos": 1, "ventas": "80.00", "ahorro": "6.40" }
}
```
`disponible`: el link abre la tienda (aprobada y visible). `este_mes`: pedidos
**entregados** que llegaron por el link desde el 1 del mes; `ahorro` = la comisión
normal de esas ventas menos la que se cobró.

`PUT /negocios/{id}/link` 🔒 `{ "slug": "pollo-feliz" }` — cambiar cómo termina
(responde igual que el `GET`). El link anterior y los afiches impresos dejan de
funcionar. **422** en `slug` si tiene menos de 3 o más de 30 caracteres, algo que
no sea letras sin tilde, números y guiones, una palabra reservada (`admin`,
`app`, `api`…) o si otra tienda ya lo usa.

En los pedidos, `origen` (`app` o `link_tienda`) viene siempre; `comision` (la
comisión de MDR Market en ese pedido) solo para la tienda.

### Cupones y saldo MDR 🔒

Los dos son descuentos que **paga MDR Market**, no la tienda: solo bajan el
precio de los **productos** (el envío se paga completo) y la comisión de la
tienda se sigue calculando sobre el precio completo. Lo que MDR Market pone se
resta de la comisión que la tienda le debe (si es más, MDR Market le paga la
diferencia).

**Cupones** (los crea el administrador en `/admin` → Cupones): `porcentaje` (con
`tope` opcional) o `monto` fijo; compra mínima en productos, solo una tienda,
solo el primer pedido, usos en total, usos por cliente (1 por defecto) y fechas.
Un uso cuenta mientras el pedido no esté cancelado o rechazado.

`POST /cupones/validar` `{ "codigo": "bienvenido10", "negocio_id": 3, "subtotal": 44 }`
— para mostrarlo en el checkout antes de pedir (no lo gasta):
```json
{ "codigo": "BIENVENIDO10", "descripcion": "10 % en tu primer pedido", "texto": "10 % de descuento (hasta Bs 15.00)", "descuento": "4.40" }
```
**422** en `cupon` con el motivo: "Ese cupón no existe. Revisa que esté bien
escrito.", "Este cupón ya venció.", "Este cupón es solo para «Tienda».", "Este
cupón es para compras desde Bs 30.00 en productos.", "Este cupón es solo para
tu primer pedido.", "Este cupón ya se terminó.", "Ya usaste este cupón." …
El código no distingue mayúsculas ni espacios.

**Saldo MDR**: dinero dentro de la app que solo sirve para pagar productos (no
se retira ni se transfiere; se pierde al eliminar la cuenta). Se gana:
- **Invitar a un amigo**: cuando el amigo recibe su primer pedido de al menos
  `compra_minima_invitacion` (30 Bs) en productos, los dos ganan `bono_invitacion`
  (10 Bs). El código se pone solo en cuentas nuevas (antes de recibir un pedido);
  no vale el propio ni el de alguien que uno invitó.
- **Vuelto**: `cashback_pct` (2 %) de lo que pagó en productos, al recibir cada pedido.
- **Regalo** del administrador (`/admin` → Usuarios → "Regalar saldo").

Los tres valores se cambian en `/admin` → Configuración (0 apaga cada uno).

`GET /saldo`:
```json
{
  "saldo": "12.50",
  "codigo_invitacion": "ANARG2",
  "url_app": "https://…/app/",
  "bono_invitacion": "10.00", "compra_minima_invitacion": "30.00", "cashback_pct": 2,
  "invitado_por": "Beto",
  "puede_poner_codigo": false,
  "invitados": 2, "ganado_invitando": "20.00",
  "movimientos": [
    { "id": 3, "tipo": "pago", "monto": "-7.50", "saldo_despues": "12.50", "descripcion": "Usaste tu saldo en el pedido #40", "pedido_id": 40, "fecha": "2026-12-06T14:00:00Z" }
  ]
}
```
`tipo`: `invitacion`, `regalo`, `cashback`, `pago` o `devolucion` (los últimos 50).

`POST /saldo/invitacion` `{ "codigo": "EMMA7KQ" }` — poner el código de quien lo
invitó (responde igual que `GET /saldo`). **422** en `codigo`: "Ese código no
existe…", "No puedes usar tu propio código.", "Ya pusiste el código de quien te
invitó.", "El código de invitación es para cuentas nuevas…".

Al pedir (`POST /pedidos`) se mandan `cupon` y/o `usar_saldo: true` (ver abajo).
Si el pedido se cancela o se rechaza, el saldo usado vuelve (movimiento
`devolucion`) y el uso del cupón se libera. Las ganancias de saldo llegan como
notificación `saldo_ganado` (abre `/saldo`).

### Envío 🔒

`POST /envio/cotizar` `{ "negocio_id": 4, "latitud": -17.7895, "longitud": -63.1803, "productos": [21, 22] }`
```json
{ "costo_envio": "5.00", "distancia_km": 3.2, "anillo": 3, "tarifa_servicio": "0.00" }
```
Fuera de cobertura → **422** en `latitud`. Tarifas: hasta 3 km 3 Bs · 6 km 5 Bs ·
10 km 8 Bs · 15 km 12 Bs · 20 km 15 Bs · 30 km 20 Bs (editables en `/admin`).

### Pedidos del cliente 🔒

`POST /pedidos` — a **un** negocio:
```json
{
  "negocio_id": 4,
  "direccion_id": 7,
  "metodo_pago": "efectivo",
  "notas": "Tocar el timbre",
  "cupon": "BIENVENIDO10",
  "usar_saldo": true,
  "items": [ { "producto_id": 21, "cantidad": 2, "notas": "sin cebolla" } ]
}
```
- En vez de `direccion_id` se puede mandar `direccion`, `referencia`, `latitud` y `longitud`.
- `cupon` y `usar_saldo` son opcionales. Primero se aplica el cupón y después el
  saldo, hasta cubrir los productos (nunca el envío). Si el cupón ya no sirve →
  **422** en `cupon` con el motivo (la app lo quita y lo avisa).
- `paga_con` (efectivo) tiene que alcanzar el total **ya descontado**.
- `metodo_pago`: **`efectivo`** (se paga al recibir) o **`qr`** (se le paga a la tienda con su QR,
  ver abajo). `qr` solo si la tienda subió su QR de cobro (**422** si no).
  Tarjeta y transferencia ya no se aceptan (**422** "Elige pagar en efectivo o con QR.").
- El precio de cada producto lo pone la API (con la oferta vigente).
- **422** con el motivo: negocio cerrado o no disponible, producto agotado
  ("Solo quedan 2 de «…»" en `items.0.cantidad`), pedido mínimo (`items`),
  fuera de cobertura (`latitud`), pedir a tu propio negocio (`negocio_id`).

Respuesta **201** (igual que `GET /pedidos/{id}`):
```json
{
  "id": 42,
  "estado": "pendiente",
  "negocio": { "id": 4, "nombre": "FarmaSuper", "logo_url": "…", "telefono": "…", "direccion": "…", "latitud": -17.76, "longitud": -63.16 },
  "direccion_entrega": "Calle Libertad 123",
  "referencia_entrega": "Portón negro",
  "latitud_entrega": -17.7895, "longitud_entrega": -63.1803,
  "notas": "Tocar el timbre",
  "subtotal": "44.80", "costo_envio": "5.00", "tarifa_servicio": "0.00", "descuento": "0.00", "total": "49.80",
  "cupon": null, "descuento_cupon": "0.00", "saldo_usado": "0.00",
  "metodo_pago": "efectivo", "estado_pago": "pendiente",
  "codigo_entrega": "4821",
  "distancia_km": 3.2,
  "motivo_cancelacion": null,
  "items": [ { "id": 1, "producto_id": 21, "nombre": "Crema…", "imagen_url": "…", "precio_unitario": "22.40", "cantidad": 2, "subtotal": "44.80", "notas": "sin cebolla" } ],
  "historial": [ { "estado": "pendiente", "motivo": null, "fecha": "2026-10-09T16:30:00.000000Z" } ],
  "acciones": ["cancelado"],
  "created_at": "…", "confirmado_en": null, "entregado_en": null, "cancelado_en": null
}
```
- `codigo_entrega` (**PIN**) solo lo recibe el comprador; el negocio lo pide al entregar.
- `acciones` = a qué estados puede pasarlo quien pregunta (para mostrar los botones).
- Cuando está `entregado`, el comprador recibe además `mis_resenas`:
  `{ "negocio": {"estrellas": 4, …} | null, "productos": [ {"producto_id": 21, "estrellas": 5, …} ] }`.
- El negocio no recibe el PIN, pero sí `cliente: { "nombre", "telefono" }`.
- `descuento` = `descuento_cupon` + `saldo_usado`; `total` = `subtotal` + `costo_envio`
  + `tarifa_servicio` − `descuento`. La tienda recibe además `pagado_por_mdr` (lo que
  MDR Market le paga por ese descuento; `0.00` si el pedido se canceló o rechazó).

`GET /pedidos` — mis pedidos (de a 20, con `total_items`).
`POST /pedidos/{id}/cancelar` `{ "motivo": "…" }` — solo mientras está `pendiente`.

#### Pago con QR (el dinero va directo a la tienda)
MDR Market no recibe el dinero: el cliente le paga a la tienda con el QR de
cobro de su banco y envía el comprobante; la tienda revisa en su banco que
llegó y lo confirma.

**La tienda sube su QR** (`dueno.negocio`):
- `POST /negocios/{n}/qr-cobro` (multipart): `imagen` (jpg/png/webp, hasta 5 MB),
  `titular` (a nombre de quién sale, obligatorio) y `banco` (opcional). La API
  revisa que la imagen tenga un QR (**422** en `imagen` si no) y la guarda en
  privado, re-codificada.
- `GET /negocios/{n}/qr-cobro` — la imagen (solo el dueño).
- `DELETE /negocios/{n}/qr-cobro` — deja de recibir QR (**422** si tiene pedidos
  esperando un pago con QR).
- En `GET /negocios` (mis negocios) cada uno trae `qr_cobro: { titular, banco, actualizado_en } | null`.
- En las tiendas y en la cotización viene `acepta_qr` (si es `false`, la app no ofrece QR).

**El cliente paga** (pedido con `metodo_pago: "qr"`):
1. El pedido trae `pago_qr` (al comprador y a la tienda, no al repartidor):
   ```json
   "pago_qr": {
     "titular": "Sabor Cruceño SRL", "banco": "Banco de prueba",
     "tiene_comprobante": false, "comprobante_subido_en": null,
     "numero_operacion": null, "motivo_rechazo": null, "confirmado_en": null,
     "comprobantes_enviados": 0, "maximo_comprobantes": 3,
     "pagar_antes": "2026-12-05T18:10:00Z", "devuelto_en": null
   }
   ```
2. `GET /pedidos/{id}/qr-cobro` — la imagen del QR de la tienda (comprador o tienda).
3. Paga en la app de su banco y envía la captura:
   `POST /pedidos/{id}/comprobante` (multipart): `imagen` y, si quiere,
   `numero_operacion` (letras, números y guiones, hasta 40). `estado_pago` pasa a
   **`en_revision`** y la tienda recibe "Revisa el pago del pedido #N".
   - Hasta **3** comprobantes por pedido; el mismo comprobante (o el mismo número
     de operación) no sirve para otro pedido (**422** en `comprobante`).
   - `GET /pedidos/{id}/comprobante` — la imagen (comprador o tienda).
4. Tiene **10 minutos** para pagar y enviar el comprobante (`pagar_antes`); si no,
   el pedido se cancela solo ("No se pagó con QR a tiempo").

**La tienda revisa** — `POST /negocios/{n}/pedidos/{p}/pago`:
- `{ "llego": true }` → `estado_pago: pagado` y el pedido queda **aceptado**
  (con QR se acepta así, no con `PUT …/estado`: mientras espera el pago sus
  `acciones` no traen `confirmado`).
- `{ "llego": false, "motivo": "No llegó a mi cuenta" }` → vuelve a `pendiente` con
  `motivo_rechazo`, y el cliente puede enviar otro comprobante (si le quedan).
- Tiene **15 minutos** desde que llega el comprobante; si no responde, el pedido
  se rechaza solo ("La tienda no revisó el pago a tiempo") y queda por devolver.

**Devoluciones.** Si se cancela o rechaza un pedido con el comprobante enviado o
el pago confirmado, `estado_pago` pasa a **`por_devolver`** y la tienda debe
devolver el dinero (el chat del pedido sigue abierto para coordinarlo):
- `POST /negocios/{n}/pedidos/{p}/devolucion` `{ "devuelto": true }` → `reembolsado`
  y el cliente recibe "Te devolvieron tu pago".
- `{ "devuelto": false }` (el dinero nunca llegó) → `fallido`. Solo si la tienda
  no había confirmado el pago (**422** "Ya confirmaste que este pago llegó…").

| `estado_pago` | Significa |
|---|---|
| `pendiente` | Falta pagar (o la tienda rechazó el comprobante) |
| `en_revision` | Comprobante enviado; la tienda lo revisa |
| `pagado` | La tienda confirmó que le llegó |
| `por_devolver` | Pedido cancelado con pago: la tienda tiene que devolverlo |
| `reembolsado` | La tienda devolvió el pago |
| `fallido` | La tienda dice que el pago no llegó |

| `estado` | Texto en la app | Lo cambia |
|---|---|---|
| `pendiente` | Esperando al negocio | — |
| `confirmado` | Aceptado | Comerciante |
| `preparando` | Preparando | Comerciante |
| `listo` | Listo | Comerciante |
| `en_camino` | En camino | Solo el repartidor que lo aceptó (lo recogió) |
| `entregado` | Entregado | Solo el repartidor que lo aceptó, con el PIN del cliente |
| `cancelado` / `rechazado` | Cancelado / Rechazado | Cliente (pendiente), comerciante (con motivo), admin |

### Reseñas 🔒

`PUT /resenas` — crea o edita la del usuario (una por producto o negocio):
```json
{ "tipo": "negocio", "negocio_id": 4, "estrellas": 4, "comentario": "Muy amable" }
{ "tipo": "producto", "producto_id": 21, "estrellas": 5 }
```
Antes de recibir un pedido → **422** "Solo puedes reseñar después de recibir un pedido".

### Comerciante: `/negocios/{negocio}/…` 🔒 (solo el dueño; a otro le responde 404)

| Ruta | Para qué |
|---|---|
| `POST /negocios/{id}` | Editar perfil (multipart; `foto` opcional). Campos de `POST /negocios` + `tiempo_preparacion_min`, `pedido_minimo` |
| `PATCH …/abierto` `{abierto}` | Abrir o cerrar ahora (cerrado no recibe pedidos) |
| `PUT …/horario` | `{"horarios": [{"dia_semana": 1, "hora_apertura": "08:00", "hora_cierre": "20:00"}]}` (1 = lunes) |
| `GET …/resumen` | Pedidos nuevos y en curso, montos de hoy y del mes, productos activos, `productos_sin_stock`, `productos_agotados` (hasta 5 nombres, para el aviso "Stock insuficiente"), `unidades_en_stock` y `pagado_por_mdr_mes` (cupones y saldo MDR de sus pedidos entregados del mes, que pone MDR Market) |
| `GET …/productos` | Mis productos (también los ocultos), con `costo`, `stock`, `disponible`, `categoria_vehiculo_id` |
| `POST …/productos` | Nuevo (multipart): `nombre`, `categoria_id` (**subcategoría**), `precio`, `costo`, `precio_oferta`, `oferta_fin`, **`stock` (obligatorio, al menos 1)**, `disponible` (1/0), `categoria_vehiculo_id` (1 moto · 2 auto · 3 camión), `foto` |
| `POST …/productos/{p}` | Editar (multipart, mismos campos; `stock` obligatorio, 0 o más) |
| `PATCH …/productos/{p}/stock` `{stock}` | **Renovar stock**: cuántas unidades hay ahora, sin editar lo demás |
| `PATCH …/productos/{p}/disponible` | Mostrar u ocultar |
| `DELETE …/productos/{p}` | Eliminar |
| `GET …/pedidos?grupo=nuevos\|en_curso\|terminados` | Pedidos que llegan |
| `PUT …/pedidos/{p}/estado` | `confirmado` → `preparando` → `listo` (ej. `{"estado": "confirmado"}`) · rechazar/cancelar con `motivo`. "En camino" y "entregado" los hace el repartidor |
| `GET/POST …/registros`, `DELETE …/registros/{r}` | Compras (`producto_id`, `cantidad`, `costo_unitario`, `proveedor`) y gastos (`descripcion`, `monto`); `fecha` opcional |
| `GET …/reporte?desde&hasta&agrupar=dia\|semana\|mes\|anio` | `totales` y `periodos` (ventas, costo, ganancia bruta, compras, gastos, comisiones, ganancia neta, flujo de caja) |
| `GET …/reporte-productos?desde&hasta` | Por producto: vendidas, ventas, ganancia, margen |
| `GET …/resenas` · `PUT …/resenas/{r}/respuesta` | Reseñas del negocio y sus productos, con el resumen por estrellas; responder |

Fechas de los filtros: `AAAA-MM-DD` en hora de Bolivia.

### Repartidor: llevar pedidos 🔒 (módulo 8)

Para ver y aceptar pedidos tiene que estar **aprobado**, **sin sanción**, con su
**vehículo aprobado** y **en línea**. Si no: **403** con el motivo
(*"Tu cuenta de repartidor todavía no está aprobada."*, *"…está suspendida."*,
*"Tu vehículo todavía no está aprobado."*) o **422** *"Ponte en línea para ver y aceptar pedidos."*.

| Ruta | Para qué |
|---|---|
| `PUT /repartidor/disponible` | `{"disponible": true, "latitud": -17.78, "longitud": -63.18}` (ubicación opcional). Responde `{disponible, latitud, longitud}`. Desconectarse siempre se puede |
| `GET /repartidor/pedidos-disponibles` | Pedidos `listo` sin repartidor que su vehículo puede llevar (ver abajo) |
| `POST /pedidos/{id}/aceptar` | Lo toma. Responde el pedido (formato de `GET /pedidos/{id}`) |
| `GET /repartidor/pedido-actual` | `{"pedido": {...}}` o `{"pedido": null}` |
| `PUT /repartidor/pedidos/{id}/estado` | `{"estado": "en_camino"}` (lo recogió) · `{"estado": "entregado", "codigo": "4821"}` |
| `POST /pedidos/{id}/soltar` | Antes de recogerlo: vuelve a quedar disponible (`motivo` opcional) |
| `GET /repartidor/entregas` | Sus entregas (de a 20, más reciente primero) + `resumen: {entregas, total_envios}` |

`GET /repartidor/pedidos-disponibles` (sin datos del cliente hasta aceptarlo):
```json
[
  { "id": 42,
    "negocio": { "id": 4, "nombre": "Pollos Marta", "logo_url": "…", "direccion": "Av. Busch 1234", "latitud": -17.7745, "longitud": -63.1935 },
    "direccion_entrega": "Calle Libertad 123", "referencia_entrega": "Portón negro",
    "distancia_km": 2.4, "distancia_al_negocio_km": 0.8,
    "costo_envio": "5.00", "total": "73.00", "metodo_pago": "efectivo",
    "tamano": "Liviano", "total_items": 3, "created_at": "…" }
]
```
- `distancia_km`: del negocio a la casa del cliente. `distancia_al_negocio_km`: de
  donde está el repartidor al negocio (`null` si no mandó su ubicación).
- Con ubicación, del negocio más cercano al más lejano; sin ella, el que espera hace más tiempo primero.
- Solo los del tamaño de su vehículo o más chicos (liviano < mediano < grande):
  a una moto no le aparece un pedido de camión.
- Sus propias compras (o pedidos de su negocio) aparecen con `"propio": true`: no
  los puede aceptar (los lleva otro repartidor). Los demás traen `"propio": false`.

**Documentos vencidos.** Con un documento aprobado que ya venció (licencia de conducir, SOAT
de su vehículo), `PUT /repartidor/disponible` con `disponible: true` y `POST /pedidos/{id}/aceptar`
responden **422** `{"message": "Tu licencia de conducir venció el 12/11/2026. Sube la nueva para seguir repartiendo."}`
(si ya subió el nuevo y falta que lo aprueben: *"…Cuando aprobemos el documento nuevo podrás seguir repartiendo."*).
Desconectarse siempre se puede.

**Permisos del negocio vencidos.** Si a una licorería o farmacia se le vence un permiso
(autorización de alcohol, licencia de funcionamiento, resolución del SEDES), sus bebidas alcohólicas
o medicamentos dejan de salir en el catálogo (`GET /productos`, `GET /tiendas/{id}`; `GET /productos/{id}` → 404)
y no se pueden pedir (**422** en `items.N.producto_id`: *"Un producto de tu carrito ya no está disponible…"*),
igual que si nunca hubiera tenido el permiso. Vuelve cuando suba uno nuevo y lo aprueben.
El comerciante lo ve en `GET /me/faltantes/comerciante` (`vencido: true`).

Reglas y errores (**422**, en `errors.pedido`):

| Caso | Mensaje |
|---|---|
| Ya lleva otro (uno a la vez) | *Ya tienes un pedido en curso. Entrégalo antes de aceptar otro.* |
| Dos repartidores aceptan a la vez: el segundo | *Otro repartidor ya aceptó este pedido.* |
| Ya no está "listo" | *Este pedido ya no está disponible.* |
| Vehículo chico | *Este pedido necesita un vehículo más grande.* |
| Soltar después de recogerlo | *Ya lo recogiste: ahora tienes que entregarlo.* |
| PIN equivocado (en `errors.codigo`) | *El PIN no coincide. Pídeselo de nuevo al cliente.* |
| 5 PIN equivocados en el mismo pedido (en `errors.codigo`, 15 min bloqueado) | *Demasiados PIN equivocados. Espera N min y confirma el PIN con el cliente.* |

- Un pedido de **otro** repartidor responde **404**.
- El repartidor ve nombre y teléfono del cliente, **nunca el PIN**.
- **El local no entrega:** el comerciante nunca puede poner `en_camino` ni
  `entregado` (→ **422** en `estado`: *"Solo el repartidor de la app recoge y
  entrega el pedido."*). Con el pedido `listo` y **sin** repartidor, sus `acciones`
  son `["cancelado"]` (la app muestra "Buscando repartidor…"); **con** repartidor,
  `[]` (la app muestra "Lo lleva…").
- Avisos (`notificacion`) al cliente y al negocio al aceptar (`pedido_asignado`),
  recoger (`pedido_en_camino`) y entregar (`pedido_entregado`).

**Quién lo lleva.** En `GET /pedidos/{id}` (cliente) y `GET /negocios/{n}/pedidos/{id}`
(negocio) viene `repartidor` (`null` si nadie lo tomó) y el tamaño que necesita:
```json
"repartidor": { "nombre": "Diego Rodríguez", "telefono": "70011122", "vehiculo": "Moto", "placa": "1234-ABC", "color": "Rojo" },
"tamano": "Liviano",
"recogido_en": "2026-10-30T16:10:00.000000Z"
```

---

### Rastreo en el mapa 🔒 (módulo 9) ✅

`POST /repartidor/ubicacion` `{ "latitud": -17.78012, "longitud": -63.19021 }` — la
app del repartidor lo manda cada 7 s mientras lleva un pedido. **201**
`{"pedido_id": 42, "guardada": true}`. Sin pedido activo → **422**; coordenadas
inválidas o `0,0` → **422**; más seguido que cada 3 s → **429**.

`GET /pedidos/{id}/seguimiento` — solo el cliente dueño y el negocio (otro → **404**).
La app del cliente lo consulta cada 6 s:
```json
{
  "pedido_id": 42, "estado": "en_camino",
  "repartidor": { "nombre": "Diego Rodríguez", "vehiculo": "Moto", "placa": "SCZ-1234" },
  "ubicacion_repartidor": { "latitud": -17.78012, "longitud": -63.19021,
                            "actualizado_en": "…", "hace_segundos": 4 },
  "negocio": { "nombre": "FarmaSuper", "latitud": -17.7696, "longitud": -63.1658 },
  "destino": { "direccion": "Calle Libertad 123", "latitud": -17.7845, "longitud": -63.1812 },
  "distancia_km": 2.4, "tiempo_estimado_min": 6, "velocidad_kmh": 25
}
```
- `repartidor` y `ubicacion_repartidor` solo mientras lo lleva (aceptado o en camino);
  al entregarse o cancelarse vienen `null` (privacidad).
- Tiempo = distancia que falta (línea recta × `factor_ruta`) ÷ velocidad
  (`velocidad_promedio_kmh` en `configuracion`, 25 km/h si no existe).

## Parte 3 — Lo que falta ⏳

### Reseñas del repartidor (módulo 10)
`PUT /resenas` con `{ "tipo": "repartidor", "repartidor_id": 5, "estrellas": 4 }`
(la base ya lo acepta; falta habilitarlo en la API cuando exista el repartidor).

---

## Consejo para maquetar antes de que exista la API

En `app/lib/features/<feature>/data/` crea el repositorio con dos versiones: una
**falsa** que devuelve los JSON de este documento y la **real** que llama a la
API. Las pantallas usan el provider de Riverpod; cuando la ruta exista, solo se
cambia qué versión entrega el provider, sin tocar las pantallas.
