-- ============================================================================
-- MediControl — Views e stored procedures (MySQL 8)
-- Execute depois de 01_criacao_tabelas.sql:
--   mysql -u root -p < 02_views_procedures.sql
-- ============================================================================

USE medicontrol;

-- ----------------------------------------------------------------------------
-- Histórico de medicação (RF010, RF011, RF023): lista cada ingestão
-- prevista com medicamento, dose, horário, status e confirmação.
-- Usada pelo responsável e pelo médico para acompanhar o paciente.
-- ----------------------------------------------------------------------------
CREATE VIEW vw_historico_medicacao AS
SELECT
  p.id AS paciente_id,
  u.nome AS paciente,
  m.nome AS medicamento,
  m.dosagem,
  r.data_hora_prevista,
  r.status,
  r.data_hora_confirmacao
FROM registro_ingestao r
JOIN horario_medicamento h ON h.id = r.horario_medicamento_id
JOIN medicamento m ON m.id = h.medicamento_id
JOIN paciente p ON p.id = m.paciente_id
JOIN usuario u ON u.id = p.id;

-- ----------------------------------------------------------------------------
-- Adesão ao tratamento por paciente (RF023): total previsto, total
-- confirmado, total omitido e percentual de adesão.
-- ----------------------------------------------------------------------------
CREATE VIEW vw_adesao_paciente AS
SELECT
  p.id AS paciente_id,
  u.nome AS paciente,
  COUNT(*) AS total_previsto,
  SUM(r.status = 'confirmado') AS total_confirmado,
  SUM(r.status = 'omitido') AS total_omitido,
  ROUND(100 * SUM(r.status = 'confirmado') / COUNT(*), 1) AS percentual_adesao
FROM registro_ingestao r
JOIN horario_medicamento h ON h.id = r.horario_medicamento_id
JOIN medicamento m ON m.id = h.medicamento_id
JOIN paciente p ON p.id = m.paciente_id
JOIN usuario u ON u.id = p.id
GROUP BY p.id, u.nome;

-- ----------------------------------------------------------------------------
-- Registrar a confirmação de ingestão (RF007, RF019): o paciente marca o
-- medicamento como tomado, registrando data e hora. Só altera registros
-- que ainda estão pendentes.
-- ----------------------------------------------------------------------------
DELIMITER //

CREATE PROCEDURE sp_registrar_confirmacao (IN p_registro_id INT)
BEGIN
  UPDATE registro_ingestao
     SET status = 'confirmado',
         data_hora_confirmacao = NOW()
   WHERE id = p_registro_id
     AND status = 'pendente';
END //

-- ----------------------------------------------------------------------------
-- Medicamentos do dia (RF005, RF018): lista os medicamentos de um paciente
-- em uma data, com horário, dose e status da ingestão.
-- ----------------------------------------------------------------------------
CREATE PROCEDURE sp_medicamentos_do_dia (IN p_paciente_id INT, IN p_data DATE)
BEGIN
  SELECT
    m.nome AS medicamento,
    m.dosagem,
    h.horario,
    r.status
  FROM medicamento m
  JOIN horario_medicamento h ON h.medicamento_id = m.id
  LEFT JOIN registro_ingestao r
    ON r.horario_medicamento_id = h.id
   AND DATE(r.data_hora_prevista) = p_data
  WHERE m.paciente_id = p_paciente_id
  ORDER BY h.horario;
END //

DELIMITER ;
