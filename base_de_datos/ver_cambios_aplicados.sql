-- Qué cambios de cambios/ tiene una base: 1 = ya está, 0 = falta.
-- Solo lee, no cambia nada. Se corre sobre la base que se quiere revisar, ej.:
--   mysql -u root --default-character-set=utf8mb4 mdrmarket_new -e "source ver_cambios_aplicados.sql"
-- Al agregar un archivo a cambios/, agregar aquí su fila.
SELECT '2026-10-14_verificacion_dos_pasos_admin.sql' AS cambio,
       (SELECT COUNT(*) > 0 FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'usuario' AND COLUMN_NAME = 'app_authentication_secret') AS aplicado
UNION ALL
SELECT '2026-10-15_foto_rostro.sql',
       (SELECT COUNT(*) > 0 FROM tipo_documento WHERE codigo = 'foto_rostro')
UNION ALL
SELECT '2026-10-28_imagenes_ejemplo_png.sql',
       (SELECT COUNT(*) = 0 FROM producto_imagen WHERE url LIKE '%/ffffff?text=%')
   AND (SELECT COUNT(*) = 0 FROM negocio WHERE logo_url LIKE '%/ffffff?text=%' OR banner_url LIKE '%/ffffff?text=%')
UNION ALL
SELECT '2026-11-16_plazos_de_pedidos.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pedido' AND COLUMN_NAME = 'paga_con')
UNION ALL
SELECT '2026-11-18_bebidas_licorerias_farmacias_terminos.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'usuario' AND COLUMN_NAME = 'terminos_version')
UNION ALL
SELECT '2026-11-30_vencimientos_y_bitacora.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'bitacora_admin')
UNION ALL
SELECT '2026-12-05_notificaciones_push_web.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'dispositivo' AND COLUMN_NAME = 'clave_p256dh')
UNION ALL
SELECT '2026-12-05_chat_del_pedido.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'mensaje_pedido')
UNION ALL
SELECT '2026-12-05_pago_qr_con_comprobante.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'pedido' AND COLUMN_NAME = 'comprobante_url')
UNION ALL
SELECT '2026-12-05_link_propio_de_tienda.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'llegada_link')
UNION ALL
SELECT '2026-12-06_cupones_y_saldo.sql',
       (SELECT COUNT(*) > 0 FROM information_schema.TABLES
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'movimiento_saldo');
