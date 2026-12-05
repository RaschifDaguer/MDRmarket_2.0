-- Pago con QR de verdad (MDR-24). Antes el cobro con QR era simulado. Ahora:
-- 1. La tienda sube el QR de cobro que le da su banco (se guarda en privado).
-- 2. El cliente paga con la app de su banco escaneando ese QR y envía la
--    foto (captura) del comprobante.
-- 3. La tienda revisa en su banco que el dinero llegó: si llegó, confirma el
--    pago y el pedido queda aceptado; si no, lo rechaza con un motivo y el
--    cliente puede enviar otro comprobante (hasta 3 veces).
-- El dinero va directo a la cuenta de la tienda: MDR Market no lo recibe.
-- Si un pedido ya pagado (o con el comprobante en revisión) se cancela o se
-- rechaza, la tienda tiene que devolver el dinero y marcarlo en la app.

-- ---------------------------------------------------------------------
-- 1. Negocio: su QR de cobro
-- ---------------------------------------------------------------------
ALTER TABLE negocio
  ADD COLUMN qr_cobro_url VARCHAR(255) NULL
    COMMENT 'QR de cobro del banco de la tienda (ruta en el disco privado). Sin QR no recibe pagos con QR' AFTER banner_url,
  ADD COLUMN qr_cobro_banco VARCHAR(60) NULL COMMENT 'Banco del QR (lo escribe la tienda)' AFTER qr_cobro_url,
  ADD COLUMN qr_cobro_titular VARCHAR(120) NULL
    COMMENT 'A nombre de quién sale el pago (el cliente lo compara en la app de su banco)' AFTER qr_cobro_banco,
  ADD COLUMN qr_cobro_actualizado_en TIMESTAMP NULL AFTER qr_cobro_titular;

-- ---------------------------------------------------------------------
-- 2. Pedido: estados del pago y el comprobante
-- ---------------------------------------------------------------------
-- estado_pago:
--   pendiente    = falta pagar (o la tienda rechazó el comprobante)
--   en_revision  = el cliente envió el comprobante y la tienda lo revisa
--   pagado       = la tienda confirmó que el dinero llegó (en efectivo: al entregar)
--   por_devolver = se canceló o rechazó un pedido ya pagado: la tienda debe devolver el dinero
--   reembolsado  = la tienda devolvió el dinero
--   fallido      = la tienda dice que el pago nunca llegó (el cliente puede reportarlo)
-- referencia_pago pasa a ser el número de operación que escribe el cliente
-- (lo trae el comprobante); antes era la referencia del cobro simulado.
ALTER TABLE pedido
  MODIFY COLUMN estado_pago ENUM('pendiente','en_revision','pagado','por_devolver','reembolsado','fallido')
    NOT NULL DEFAULT 'pendiente',
  MODIFY COLUMN referencia_pago VARCHAR(100) NULL COMMENT 'QR: número de operación del comprobante (opcional)',
  ADD COLUMN comprobante_url VARCHAR(255) NULL
    COMMENT 'Foto del comprobante del pago con QR (disco privado). Se borra a los días de terminar el pedido' AFTER pagado_en,
  ADD COLUMN comprobante_hash CHAR(64) NULL
    COMMENT 'SHA-256 del comprobante: el mismo no sirve para dos pedidos' AFTER comprobante_url,
  ADD COLUMN comprobante_subido_en TIMESTAMP NULL AFTER comprobante_hash,
  ADD COLUMN comprobantes_enviados TINYINT UNSIGNED NOT NULL DEFAULT 0
    COMMENT 'Cuántas veces envió el comprobante (máximo 3)' AFTER comprobante_subido_en,
  ADD COLUMN pago_revisado_en TIMESTAMP NULL
    COMMENT 'Cuándo la tienda confirmó o rechazó el comprobante' AFTER comprobantes_enviados,
  ADD COLUMN pago_motivo_rechazo VARCHAR(255) NULL
    COMMENT 'Por qué la tienda rechazó el comprobante' AFTER pago_revisado_en,
  ADD COLUMN devuelto_en TIMESTAMP NULL
    COMMENT 'Cuándo la tienda marcó el pago como devuelto (o como no recibido)' AFTER pago_motivo_rechazo,
  ADD KEY idx_pedido_comprobante_hash (comprobante_hash),
  ADD KEY idx_pedido_negocio_referencia (negocio_id, referencia_pago),
  ADD KEY idx_pedido_estado_pago (estado_pago);

-- Las referencias del cobro simulado ya no sirven (no son de ningún banco).
UPDATE pedido SET referencia_pago = NULL WHERE metodo_pago = 'qr' AND referencia_pago LIKE 'QR-%';

-- ---------------------------------------------------------------------
-- 3. Plazos y cuánto se guardan los comprobantes
-- ---------------------------------------------------------------------
UPDATE configuracion
   SET descripcion = 'Minutos que tiene el cliente para pagar con QR y enviar el comprobante; después el pedido se cancela solo'
 WHERE clave = 'minutos_para_pagar_qr';

INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at) VALUES
  ('minutos_para_revisar_pago', '15', 'int',
   'Minutos que tiene la tienda para revisar el comprobante del pago con QR; después el pedido se rechaza solo', NOW()),
  ('dias_guardar_comprobantes', '30', 'int',
   'Días que se guardan las fotos de los comprobantes de pago después de que el pedido termina', NOW())
ON DUPLICATE KEY UPDATE clave = clave;
