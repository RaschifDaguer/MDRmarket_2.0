-- Chat dentro del pedido (requisito RF12): el cliente, la tienda y el
-- repartidor se escriben desde la app. Un chat por pedido: se puede escribir
-- mientras el pedido está en curso y, cuando termina, queda solo para leer.
-- Los mensajes se borran solos a los 90 días (configuracion.dias_historial_chat).

-- Los mensajes. `rol` es el papel con el que escribió en ESE pedido (una misma
-- cuenta puede ser cliente en un pedido y repartidor en otro).
CREATE TABLE mensaje_pedido (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  pedido_id   BIGINT UNSIGNED NOT NULL,
  usuario_id  BIGINT UNSIGNED NOT NULL COMMENT 'Quién lo escribió',
  rol         ENUM('cliente','comerciante','repartidor') NOT NULL COMMENT 'Con qué papel escribió en este pedido',
  texto       VARCHAR(500) NOT NULL,
  created_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_mensaje_pedido (pedido_id, id),
  KEY idx_mensaje_usuario (usuario_id),
  KEY idx_mensaje_fecha (created_at),
  CONSTRAINT fk_mensaje_pedido  FOREIGN KEY (pedido_id)  REFERENCES pedido (id)  ON DELETE CASCADE,
  CONSTRAINT fk_mensaje_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
  COMMENT='Chat de cada pedido entre el cliente, la tienda y el repartidor';

-- Hasta qué mensaje leyó cada uno: los de después cuentan como "sin leer".
CREATE TABLE chat_lectura (
  pedido_id        BIGINT UNSIGNED NOT NULL,
  usuario_id       BIGINT UNSIGNED NOT NULL,
  ultimo_leido_id  BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT 'Último mensaje que vio',
  updated_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (pedido_id, usuario_id),
  KEY idx_chat_lectura_usuario (usuario_id),
  CONSTRAINT fk_chat_lectura_pedido  FOREIGN KEY (pedido_id)  REFERENCES pedido (id)  ON DELETE CASCADE,
  CONSTRAINT fk_chat_lectura_usuario FOREIGN KEY (usuario_id) REFERENCES usuario (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
  COMMENT='Hasta dónde leyó cada participante el chat de un pedido';

INSERT INTO configuracion (clave, valor, tipo, descripcion, updated_at)
VALUES ('dias_historial_chat', '90', 'int', 'Días que se guardan los mensajes del chat de los pedidos', NOW())
ON DUPLICATE KEY UPDATE clave = clave;

-- Limpieza diaria de los chats viejos (igual que el rastro GPS).
DROP EVENT IF EXISTS ev_limpiar_chats;
DELIMITER $$
CREATE EVENT ev_limpiar_chats
ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 8 HOUR + INTERVAL 10 MINUTE)
DO
BEGIN
  DECLARE v_dias INT DEFAULT COALESCE(
    (SELECT CAST(valor AS UNSIGNED) FROM configuracion WHERE clave = 'dias_historial_chat'), 90);
  DELETE FROM mensaje_pedido WHERE created_at < NOW() - INTERVAL v_dias DAY;
  DELETE FROM chat_lectura WHERE updated_at < NOW() - INTERVAL v_dias DAY;
END$$
DELIMITER ;
