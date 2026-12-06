-- Cupones de descuento y saldo MDR.
--
-- Los dos los paga MDR Market, no la tienda: el cliente paga el total ya con
-- el descuento (a la tienda con QR o al repartidor en efectivo) y MDR Market
-- le reconoce a la tienda ese descuento, que se resta de la comisión que la
-- tienda le debe. Si el descuento es mayor que la comisión, MDR Market le
-- debe la diferencia a la tienda. El descuento solo se aplica a los
-- productos: el envío se paga completo (es del repartidor).
--
-- Saldo MDR: dinero dentro de la app que el cliente gana (invitar a un amigo,
-- regalo del administrador, un % de vuelta al recibir su pedido) y que solo
-- sirve para pagar productos en MDR Market. No se retira ni se transfiere.

-- ---------------------------------------------------------------------
-- 1. Cupones (los crea el administrador en el panel)
-- ---------------------------------------------------------------------
CREATE TABLE cupon (
  id                 BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  codigo             VARCHAR(30)  NOT NULL COMMENT 'Lo que escribe el cliente, en mayúsculas (ej. BIENVENIDO10)',
  descripcion        VARCHAR(150) NULL COMMENT 'Para el cliente: "10 % en tu primer pedido"',
  tipo               ENUM('porcentaje','monto') NOT NULL,
  valor              DECIMAL(10,2) NOT NULL COMMENT 'Porcentaje (1 a 100) o monto fijo en Bs',
  tope               DECIMAL(10,2) NULL COMMENT 'Porcentaje: descuento máximo en Bs (NULL = sin tope)',
  compra_minima      DECIMAL(10,2) NOT NULL DEFAULT 0.00 COMMENT 'Valor mínimo de los productos para usarlo',
  solo_primer_pedido TINYINT(1) NOT NULL DEFAULT 0 COMMENT 'Solo si el cliente no tiene otros pedidos (sin contar cancelados)',
  negocio_id         BIGINT UNSIGNED NULL COMMENT 'Solo en esta tienda (NULL = en todas)',
  usos_maximos       INT UNSIGNED NULL COMMENT 'Usos en total entre todos los clientes (NULL = sin límite)',
  usos_por_usuario   SMALLINT UNSIGNED NOT NULL DEFAULT 1,
  inicia_en          TIMESTAMP NULL,
  vence_en           TIMESTAMP NULL,
  activo             TINYINT(1) NOT NULL DEFAULT 1,
  creado_por         BIGINT UNSIGNED NULL,
  created_at         TIMESTAMP NULL,
  updated_at         TIMESTAMP NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_cupon_codigo (codigo),
  CONSTRAINT chk_cupon_valores CHECK (
        valor > 0 AND (tipo = 'monto' OR valor <= 100)
    AND (tope IS NULL OR tope > 0) AND compra_minima >= 0
    AND usos_por_usuario >= 1 AND (usos_maximos IS NULL OR usos_maximos >= 1)
    AND (inicia_en IS NULL OR vence_en IS NULL OR vence_en > inicia_en)),
  CONSTRAINT fk_cupon_negocio FOREIGN KEY (negocio_id) REFERENCES negocio (id) ON DELETE CASCADE,
  CONSTRAINT fk_cupon_creador FOREIGN KEY (creado_por) REFERENCES usuario (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 2. Pedido: de dónde sale el descuento
-- ---------------------------------------------------------------------
-- descuento (ya existía) = descuento_cupon + saldo_usado. Un cupón cuenta como
-- usado mientras su pedido no esté cancelado ni rechazado.
ALTER TABLE pedido
  ADD COLUMN cupon_id BIGINT UNSIGNED NULL COMMENT 'Cupón usado (ver cupon)' AFTER descuento,
  ADD COLUMN cupon_codigo VARCHAR(30) NULL COMMENT 'Copia del código al momento del pedido' AFTER cupon_id,
  ADD COLUMN descuento_cupon DECIMAL(10,2) NOT NULL DEFAULT 0.00 COMMENT 'Parte del descuento que puso el cupón' AFTER cupon_codigo,
  ADD COLUMN saldo_usado DECIMAL(10,2) NOT NULL DEFAULT 0.00 COMMENT 'Parte del descuento pagada con el saldo MDR del cliente' AFTER descuento_cupon,
  ADD KEY idx_pedido_cupon (cupon_id, comprador_id),
  ADD CONSTRAINT fk_pedido_cupon FOREIGN KEY (cupon_id) REFERENCES cupon (id) ON DELETE SET NULL,
  ADD CONSTRAINT chk_pedido_descuentos CHECK (descuento_cupon >= 0 AND saldo_usado >= 0
                                             AND descuento_cupon + saldo_usado <= descuento
                                             AND descuento_cupon + saldo_usado <= subtotal);

-- ---------------------------------------------------------------------
-- 3. Usuario: su saldo y su código para invitar
-- ---------------------------------------------------------------------
ALTER TABLE usuario
  ADD COLUMN saldo DECIMAL(10,2) NOT NULL DEFAULT 0.00 COMMENT 'Saldo MDR: solo para pagar productos en la app' AFTER rol_activo,
  ADD COLUMN codigo_invitacion VARCHAR(12) NULL COMMENT 'Su código para invitar amigos (se arma la primera vez que lo pide)' AFTER saldo,
  ADD COLUMN invitado_por BIGINT UNSIGNED NULL COMMENT 'Quién lo invitó (los dos ganan cuando recibe su primer pedido)' AFTER codigo_invitacion,
  ADD UNIQUE KEY uq_usuario_codigo_invitacion (codigo_invitacion),
  ADD CONSTRAINT fk_usuario_invitado_por FOREIGN KEY (invitado_por) REFERENCES usuario (id) ON DELETE SET NULL,
  ADD CONSTRAINT chk_usuario_saldo CHECK (saldo >= 0);

-- ---------------------------------------------------------------------
-- 4. Movimientos del saldo (lo que entra y lo que sale)
-- ---------------------------------------------------------------------
CREATE TABLE movimiento_saldo (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  usuario_id    BIGINT UNSIGNED NOT NULL,
  tipo          ENUM('invitacion','regalo','cashback','pago','devolucion') NOT NULL
                COMMENT 'invitacion: invitó o lo invitaron · regalo: del admin · cashback: % de un pedido recibido · pago: lo usó en un pedido · devolucion: se canceló ese pedido',
  monto         DECIMAL(10,2) NOT NULL COMMENT 'Positivo = entra, negativo = sale',
  saldo_despues DECIMAL(10,2) NOT NULL,
  descripcion   VARCHAR(255) NOT NULL,
  pedido_id     BIGINT UNSIGNED NULL,
  referido_id   BIGINT UNSIGNED NULL COMMENT 'Invitación: el amigo que se registró con su código',
  creado_por    BIGINT UNSIGNED NULL COMMENT 'Regalo: el administrador que lo dio',
  created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_movimiento_saldo_usuario (usuario_id, created_at),
  -- Un pedido no da dos veces el mismo movimiento a la misma persona (doble cashback, doble devolución…).
  UNIQUE KEY uq_movimiento_saldo_pedido (pedido_id, tipo, usuario_id),
  CONSTRAINT chk_movimiento_saldo CHECK (monto <> 0 AND saldo_despues >= 0),
  CONSTRAINT fk_movimiento_saldo_usuario  FOREIGN KEY (usuario_id)  REFERENCES usuario (id) ON DELETE CASCADE,
  CONSTRAINT fk_movimiento_saldo_pedido   FOREIGN KEY (pedido_id)   REFERENCES pedido (id) ON DELETE SET NULL,
  CONSTRAINT fk_movimiento_saldo_referido FOREIGN KEY (referido_id) REFERENCES usuario (id) ON DELETE SET NULL,
  CONSTRAINT fk_movimiento_saldo_creador  FOREIGN KEY (creado_por)  REFERENCES usuario (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 5. Parámetros (se cambian en el panel: Configuración -> Parámetros)
-- ---------------------------------------------------------------------
INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at) VALUES
  ('bono_invitacion', '10', 'decimal',
   'Bs de saldo MDR que ganan el que invita y su amigo cuando el amigo recibe su primer pedido (0 = apagado)', NOW()),
  ('compra_minima_invitacion', '30', 'decimal',
   'Valor mínimo de los productos del primer pedido del amigo invitado para que los dos ganen el bono (contra cuentas falsas)', NOW()),
  ('cashback_pct', '2', 'decimal',
   '% del valor de los productos que vuelve como saldo MDR al recibir un pedido (0 = apagado)', NOW())
ON DUPLICATE KEY UPDATE clave = clave;
