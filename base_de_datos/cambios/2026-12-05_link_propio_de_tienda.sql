-- Link propio de cada tienda (por ejemplo mdrmarket.../t/pollos-marta) y su
-- afiche con QR para imprimir. Si un cliente entra a MDR Market por el link
-- (o escaneando el afiche) de una tienda, sus pedidos a esa tienda pagan la
-- comisión del link (0 % al empezar) en vez de la comisión normal, durante
-- unos días desde la última vez que entró por ese link. Así la tienda trae a
-- sus propios clientes sin regalar parte de la venta.

-- ---------------------------------------------------------------------
-- 1. Negocio: el nombre de su link
-- ---------------------------------------------------------------------
-- Se arma solo con el nombre de la tienda la primera vez que abre "Tu link"
-- en la app (ej. "Pollería Doña Marta" -> polleria-dona-marta). La tienda
-- lo puede cambiar.
ALTER TABLE negocio
  ADD COLUMN slug VARCHAR(40) NULL
    COMMENT 'Nombre del link propio de la tienda: /t/slug (minúsculas, números y guiones)' AFTER nombre,
  ADD UNIQUE KEY uq_negocio_slug (slug);

-- ---------------------------------------------------------------------
-- 2. Pedido: por dónde llegó el cliente
-- ---------------------------------------------------------------------
ALTER TABLE pedido
  ADD COLUMN origen ENUM('app','link_tienda') NOT NULL DEFAULT 'app'
    COMMENT 'link_tienda = el cliente entró por el link o el afiche de la tienda: paga la comisión del link' AFTER notas;

-- ---------------------------------------------------------------------
-- 3. Quién entró por el link de qué tienda (y cuándo fue la última vez)
-- ---------------------------------------------------------------------
CREATE TABLE llegada_link (
  usuario_id  BIGINT UNSIGNED NOT NULL,
  negocio_id  BIGINT UNSIGNED NOT NULL,
  llego_en    TIMESTAMP NOT NULL COMMENT 'Última vez que entró por el link de esta tienda',
  PRIMARY KEY (usuario_id, negocio_id),
  KEY idx_llegada_link_negocio (negocio_id, llego_en),
  CONSTRAINT fk_llegada_link_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id) ON DELETE CASCADE,
  CONSTRAINT fk_llegada_link_negocio FOREIGN KEY (negocio_id) REFERENCES negocio (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 4. Parámetros (se cambian en el panel: Configuración -> Parámetros)
-- ---------------------------------------------------------------------
INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at) VALUES
  ('comision_link_propio_pct', '0', 'decimal',
   '% de comisión en los pedidos de clientes que llegaron por el link propio de la tienda', NOW()),
  ('dias_cliente_por_link', '30', 'int',
   'Días que los pedidos de un cliente cuentan como "por el link" después de entrar por el link de una tienda', NOW())
ON DUPLICATE KEY UPDATE clave = clave;

-- Limpieza diaria: pasado ese plazo la llegada ya no sirve y se borra.
DROP EVENT IF EXISTS ev_limpiar_llegadas_link;
DELIMITER $$
CREATE EVENT ev_limpiar_llegadas_link
ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 8 HOUR + INTERVAL 20 MINUTE)
DO
BEGIN
  DECLARE v_dias INT DEFAULT COALESCE(
    (SELECT CAST(valor AS UNSIGNED) FROM configuracion WHERE clave = 'dias_cliente_por_link'), 30);
  DELETE FROM llegada_link WHERE llego_en < NOW() - INTERVAL v_dias DAY;
END$$
DELIMITER ;
