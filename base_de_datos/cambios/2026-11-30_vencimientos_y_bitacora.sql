-- Vencimiento de documentos y bitácora del panel de administración (30-nov-2026).
--
-- 1. Documentos que vencen (licencia de conducir, SOAT, permisos de licorería y
--    farmacia, licencia de funcionamiento): se guarda la fecha de vencimiento,
--    se avisa antes de que venza y la API deja de aceptarlos vencidos.
-- 2. Bitácora: qué administrador aprobó, rechazó o suspendió cada cosa, quién
--    dio permisos de administrador y quién canceló un pedido. Solo se agregan
--    filas: no se pueden cambiar ni borrar.
-- 3. Días de aviso antes del vencimiento (configuracion).
--
-- Solo AGREGA columnas, una tabla, dos triggers y una fila: no reemplaza nada
-- de lo que ya existe (va después de los cambios del 2026-11-16 y 2026-11-18).
-- La edad mínima (18 años para repartidor y comerciante) no necesita cambio
-- de base: usuario.fecha_nacimiento ya existe; la regla la aplica la API.
-- Aplicar una sola vez.

-- ---------------------------------------------------------------------
-- 1. Vencimiento de documentos
-- ---------------------------------------------------------------------
ALTER TABLE tipo_documento
  ADD COLUMN pide_vencimiento TINYINT(1) NOT NULL DEFAULT 0
    COMMENT 'Al subirlo se pide la fecha de vencimiento (licencias, SOAT, permisos)' AFTER condicion_negocio;

-- Si alguno de estos códigos no existe en la base, simplemente no cambia nada.
UPDATE tipo_documento
   SET pide_vencimiento = 1
 WHERE codigo IN ('licencia_conducir', 'soat', 'autorizacion_alcohol', 'licencia_funcionamiento', 'resolucion_sedes');

ALTER TABLE documento
  ADD COLUMN vence_en DATE NULL
    COMMENT 'Fecha de vencimiento (la escribe quien lo sube y la confirma el admin)' AFTER numero,
  ADD COLUMN aviso_vencimiento_en TIMESTAMP NULL
    COMMENT 'Cuándo se avisó que vence pronto (para no avisar dos veces)' AFTER vence_en,
  ADD COLUMN aviso_vencido_en TIMESTAMP NULL
    COMMENT 'Cuándo se avisó que ya venció' AFTER aviso_vencimiento_en,
  ADD KEY idx_documento_vence (vence_en);

INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at)
VALUES ('dias_aviso_vencimiento', '15', 'int', 'Días antes del vencimiento de un documento en que se avisa al usuario', NOW())
ON DUPLICATE KEY UPDATE clave = clave;

-- ---------------------------------------------------------------------
-- 2. Bitácora del panel de administración
-- ---------------------------------------------------------------------
CREATE TABLE bitacora_admin (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  admin_id    BIGINT UNSIGNED NULL COMMENT 'Quién lo hizo (NULL = tarea automática)',
  accion      VARCHAR(60)  NOT NULL COMMENT 'Ej. aprobar_negocio, rechazar_documento, dar_admin, cancelar_pedido',
  entidad     VARCHAR(40)  NOT NULL COMMENT 'Tabla afectada: negocio, repartidor, documento, usuario, pedido, configuracion…',
  entidad_id  BIGINT UNSIGNED NULL,
  detalle     VARCHAR(500) NULL COMMENT 'Motivo o dato cambiado, en palabras',
  created_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_bitacora_entidad (entidad, entidad_id),
  KEY idx_bitacora_admin (admin_id, created_at),
  CONSTRAINT fk_bitacora_admin FOREIGN KEY (admin_id) REFERENCES usuario (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
  COMMENT='Qué hizo cada administrador en el panel. Solo se agregan filas.';

-- Nadie (ni la API ni alguien con acceso a la base) puede cambiar o borrar
-- lo que ya se anotó. (El ON DELETE SET NULL de la llave no dispara triggers.)
DELIMITER $$
CREATE TRIGGER trg_bitacora_admin_bu BEFORE UPDATE ON bitacora_admin FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La bitácora no se puede modificar';
END$$

CREATE TRIGGER trg_bitacora_admin_bd BEFORE DELETE ON bitacora_admin FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La bitácora no se puede borrar';
END$$
DELIMITER ;
