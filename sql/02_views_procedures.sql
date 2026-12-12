-- ============================================================================
-- MediControl — Views e stored procedures (MySQL 8 / MariaDB 10.11)
-- Execute depois de 01_criacao_tabelas.sql:
--   mysql -u root -p < 02_views_procedures.sql
-- Este script pode ser executado de novo (as views são substituídas e as
-- procedures são apagadas e recriadas).
-- ============================================================================

USE medicontrol;

-- ----------------------------------------------------------------------------
-- Histórico de medicação (RF010, RF011, RF023): lista cada ingestão
-- prevista com medicamento, dose, horário, status e confirmação.
-- Usada pelo responsável e pelo médico para acompanhar o paciente.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_historico_medicacao AS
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
-- Adesão ao tratamento por paciente (RF023): total confirmado, total
-- omitido, total pendente e percentual de adesão.
-- O percentual só considera as doses já resolvidas (confirmadas ou
-- omitidas): uma dose ainda pendente pode ser tomada, então não conta
-- como falha. total_previsto continua sendo todas as doses previstas.
-- Se não houver nenhuma dose resolvida, o percentual fica NULL.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_adesao_paciente AS
SELECT
  p.id AS paciente_id,
  u.nome AS paciente,
  COUNT(*) AS total_previsto,
  SUM(r.status = 'confirmado') AS total_confirmado,
  SUM(r.status = 'omitido') AS total_omitido,
  SUM(r.status = 'pendente') AS total_pendente,
  ROUND(
    100 * SUM(r.status = 'confirmado')
      / NULLIF(SUM(r.status IN ('confirmado', 'omitido')), 0),
    1
  ) AS percentual_adesao
FROM registro_ingestao r
JOIN horario_medicamento h ON h.id = r.horario_medicamento_id
JOIN medicamento m ON m.id = h.medicamento_id
JOIN paciente p ON p.id = m.paciente_id
JOIN usuario u ON u.id = p.id
GROUP BY p.id, u.nome;

-- ----------------------------------------------------------------------------
-- Registrar a confirmação de ingestão (RF007, RF019): o paciente marca o
-- medicamento como tomado, registrando data e hora. Só altera registros
-- que ainda estão pendentes; se o registro não existe ou já foi resolvido,
-- gera um erro em vez de não fazer nada em silêncio.
-- ----------------------------------------------------------------------------
DELIMITER //

DROP PROCEDURE IF EXISTS sp_registrar_confirmacao //

CREATE PROCEDURE sp_registrar_confirmacao (IN p_registro_id INT)
BEGIN
  UPDATE registro_ingestao
     SET status = 'confirmado',
         data_hora_confirmacao = NOW()
   WHERE id = p_registro_id
     AND status = 'pendente';

  -- ROW_COUNT() é o número de linhas alteradas pelo UPDATE acima
  IF ROW_COUNT() = 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Registro não encontrado ou já confirmado/omitido';
  END IF;
END //

-- ----------------------------------------------------------------------------
-- Medicamentos do dia (RF005, RF018): lista os medicamentos de um paciente
-- em uma data, com horário, dose e status da ingestão.
-- Só entram tratamentos vigentes na data (já começaram e ainda não
-- terminaram). O status vem do registro_ingestao daquele dia; se ainda não
-- foi criado, fica NULL.
-- O filtro usa um intervalo (>= dia e < dia seguinte) em vez de
-- DATE(data_hora_prevista) = p_data, para o índice poder ser aproveitado.
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_medicamentos_do_dia //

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
   AND r.data_hora_prevista >= p_data
   AND r.data_hora_prevista < p_data + INTERVAL 1 DAY
  WHERE m.paciente_id = p_paciente_id
    AND m.data_inicio <= p_data
    AND (m.data_fim IS NULL OR m.data_fim >= p_data)
  ORDER BY h.horario;
END //

DELIMITER ;
