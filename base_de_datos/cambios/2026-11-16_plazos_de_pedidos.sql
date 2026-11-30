-- Cambios de Daner del 16-nov-2026: plazos de los pedidos, "¿con cuánto
-- pagas?", ahorro por ofertas, alistar productos, meta del repartidor,
-- etiquetas al calificar al repartidor y SOAT.
--
-- ⚠️ EN EL SERVIDOR DE LA UNIVERSIDAD YA ESTÁ APLICADO: no volver a aplicarlo ahí.
-- Este archivo se reconstruyó el 30-nov-2026 comparando la estructura de la
-- base del servidor con el script maestro (el archivo original no se había
-- publicado). Es para las bases locales y para crear una base nueva.
--
-- Va ANTES de 2026-11-18_bebidas_licorerias_farmacias_terminos.sql.
-- Aplicar una sola vez.

-- ---------------------------------------------------------------------
-- 1. Pedido: en efectivo, con cuánto paga el cliente (para dar el cambio)
-- ---------------------------------------------------------------------
ALTER TABLE pedido
  ADD COLUMN paga_con DECIMAL(10,2) NULL
    COMMENT 'Efectivo: con cuánto paga el cliente (para su cambio)' AFTER metodo_pago,
  ADD CONSTRAINT chk_pedido_paga_con CHECK (paga_con IS NULL OR paga_con >= 0),
  ADD CONSTRAINT chk_pedido_paga_con_efectivo
    CHECK (paga_con IS NULL OR (metodo_pago = 'efectivo' AND paga_con >= total));

-- ---------------------------------------------------------------------
-- 2. Ítems del pedido: precio sin oferta (para el "ahorraste") y alistado
-- ---------------------------------------------------------------------
ALTER TABLE pedido_item
  ADD COLUMN precio_original DECIMAL(10,2) NULL
    COMMENT 'Precio sin oferta al momento de la compra (para calcular el ahorro)' AFTER precio_unitario,
  ADD COLUMN alistado TINYINT(1) NOT NULL DEFAULT 0
    COMMENT 'La tienda ya alistó este producto' AFTER notas,
  ADD CONSTRAINT chk_item_precio_original CHECK (precio_original IS NULL OR precio_original >= 0);

-- Al crear el ítem, guarda el precio normal del producto (además del costo y el nombre).
DROP TRIGGER IF EXISTS trg_pedido_item_bi;
DELIMITER $$
CREATE TRIGGER trg_pedido_item_bi BEFORE INSERT ON pedido_item FOR EACH ROW
BEGIN
  IF EXISTS (SELECT 1 FROM v_sancion_activa WHERE tipo = 'retiro_producto' AND producto_id = NEW.producto_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Este producto fue retirado';
  END IF;
  UPDATE producto
     SET stock = stock - NEW.cantidad
   WHERE id = NEW.producto_id AND stock IS NOT NULL AND stock >= NEW.cantidad;
  IF ROW_COUNT() = 0 AND EXISTS (SELECT 1 FROM producto WHERE id = NEW.producto_id AND stock IS NOT NULL) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Stock insuficiente';
  END IF;
  IF NEW.costo_unitario IS NULL THEN
    SET NEW.costo_unitario = (SELECT costo FROM producto WHERE id = NEW.producto_id);
  END IF;
  IF NEW.precio_original IS NULL THEN
    SET NEW.precio_original = (SELECT precio FROM producto WHERE id = NEW.producto_id);
  END IF;
  IF NEW.producto_nombre IS NULL OR NEW.producto_nombre = '' THEN
    SET NEW.producto_nombre = (SELECT nombre FROM producto WHERE id = NEW.producto_id);
  END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- 3. Repartidor: meta de ganancia del día
-- ---------------------------------------------------------------------
ALTER TABLE repartidor
  ADD COLUMN meta_diaria DECIMAL(10,2) NULL
    COMMENT 'Meta de ganancia del día (Bs), la elige el repartidor' AFTER total_entregas,
  ADD CONSTRAINT chk_repartidor_meta CHECK (meta_diaria IS NULL OR meta_diaria >= 0);

-- ---------------------------------------------------------------------
-- 4. Reseñas: etiquetas ("Puntual", "Amable"…), solo al repartidor
-- ---------------------------------------------------------------------
ALTER TABLE resena
  ADD COLUMN etiquetas JSON NULL
    COMMENT 'Lista de etiquetas, ej. ["Puntual", "Amable"]' AFTER comentario,
  ADD CONSTRAINT chk_resena_etiquetas CHECK (etiquetas IS NULL OR JSON_TYPE(etiquetas) = 'ARRAY'),
  ADD CONSTRAINT chk_resena_etiquetas_repartidor CHECK (etiquetas IS NULL OR tipo = 'repartidor');

-- ---------------------------------------------------------------------
-- 5. SOAT para los vehículos con placa (moto, auto, camioneta, camión)
-- ---------------------------------------------------------------------
INSERT INTO tipo_documento (id, codigo, nombre, descripcion, instrucciones_revision, ambito, condicion_vehiculo, condicion_negocio, activo)
VALUES (9, 'soat', 'SOAT vigente', 'Foto del SOAT vigente del vehículo', NULL, 'vehiculo', 'requiere_placa', NULL, 1);

INSERT INTO requisito_rol (rol, tipo_documento_id, obligatorio)
VALUES ('repartidor', 9, 1);

-- ---------------------------------------------------------------------
-- 6. Plazos de los pedidos y otros valores (se cambian en el panel)
-- ---------------------------------------------------------------------
INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at) VALUES
  ('minutos_para_aceptar', '1', 'int', 'Minutos que tiene la tienda para aceptar un pedido nuevo; después se rechaza solo', NOW()),
  ('minutos_para_pagar_qr', '10', 'int', 'Minutos que tiene el cliente para pagar con QR; después el pedido se cancela solo', NOW()),
  ('minutos_listo_sin_repartidor', '30', 'int', 'Minutos que un pedido listo espera a un repartidor; después se cancela solo', NOW()),
  ('umbral_poco_stock', '5', 'int', 'Con esta cantidad o menos, el producto se muestra como "poco stock"', NOW()),
  ('velocidad_promedio_kmh', '20', 'decimal', 'Velocidad promedio del repartidor en la ciudad, para estimar el tiempo de llegada (km/h)', NOW())
ON DUPLICATE KEY UPDATE clave = clave;

-- Comisión de la plataforma: 8 % sobre los productos.
UPDATE configuracion SET valor = '8', updated_at = NOW() WHERE clave = 'comision_plataforma_pct';
