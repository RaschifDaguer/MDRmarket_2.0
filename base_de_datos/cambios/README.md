# Cambios de estructura de la base

Un archivo `.sql` por cambio, con la fecha en el nombre. Se aplican **en
orden** y **una sola vez**. Nunca se modifica un archivo que ya se aplicó: si
hay que corregir algo, se agrega un archivo nuevo.

**Nombre:** `AAAA-MM-DD_descripcion_corta.sql`, por ejemplo
`2026-12-05_agregar_propina_a_pedido.sql`.

**Contenido:** solo los `ALTER`, `CREATE` o `INSERT` del cambio, con un
comentario arriba que diga qué hace y por qué:

```sql
-- Agrega propina opcional al pedido.
ALTER TABLE pedido
  ADD COLUMN propina DECIMAL(10,2) NOT NULL DEFAULT 0.00 AFTER descuento;
```

**El mismo cambio va también en `../mdrmarketnewdatabase.sql`** (el script
maestro), que es con el que se crea una base nueva y el que usan las pruebas
automáticas de GitHub.

## Aplicar un cambio

**En tu PC** (base local `mdrmarket_new`, desde `base_de_datos/`):

```bash
mysql -u root --default-character-set=utf8mb4 mdrmarket_new < cambios/ARCHIVO.sql
```

**En el servidor de la universidad**, primero un respaldo y después el cambio
(desde `/home/remoto1/mdrmarket/servidor`, como administrador):

```bash
sudo docker compose exec -T respaldo bash /respaldo.sh ahora </dev/null
sudo docker compose exec -T db sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -uroot --default-character-set=utf8mb4 mdrmarket_new' < ../base_de_datos/cambios/ARCHIVO.sql
```

Después se publica el código que usa el cambio (`sudo ./actualizar.sh`): la
base va **antes** que el código.

## Cuáles están aplicados en el servidor

| Archivo | En el servidor |
|---|---|
| `2026-10-14_verificacion_dos_pasos_admin.sql` | Sí (venía de Aiven) |
| `2026-10-15_foto_rostro.sql` | Sí (venía de Aiven) |
| `2026-10-28_imagenes_ejemplo_png.sql` | Sí (venía de Aiven) |
| `2026-11-16_plazos_de_pedidos.sql` | Sí (aplicado a mano en noviembre; el archivo se reconstruyó comparando con el servidor) |
| `2026-11-18_bebidas_licorerias_farmacias_terminos.sql` | Sí |
| `2026-11-30_vencimientos_y_bitacora.sql` | Sí, 30-nov-2026 |
| `2026-12-05_notificaciones_push_web.sql` | No |
| `2026-12-05_chat_del_pedido.sql` | No |
| `2026-12-05_pago_qr_con_comprobante.sql` | No |
| `2026-12-05_link_propio_de_tienda.sql` | No |
| `2026-12-06_cupones_y_saldo.sql` | No |

Hasta el 30-nov-2026 estos archivos estaban en el repositorio
`MDRmarket_2.0_docker`, que se usaba cuando la base estaba en Aiven.
