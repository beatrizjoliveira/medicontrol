-- ============================================================================
-- MediControl — Function, índices e transações (MySQL 8 / MariaDB 10.11)
-- Execute depois dos scripts 01, 02 e 03:
--   mysql -u root -p < 04_funcoes_indices_transacoes.sql
-- Execute uma única vez: os índices e os exemplos de transação (que gravam
-- dados) não podem ser repetidos sem recriar o banco.
-- ============================================================================

USE medicontrol;

-- ============================================================================
-- PARTE 1 — FUNCTION
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Percentual de adesão de um paciente em um período (RF023).
-- Diferente da view vw_adesao_paciente (que olha todo o histórico), a function
-- recebe o período e devolve UM valor, então pode ser usada dentro de qualquer
-- SELECT, como se fosse uma coluna.
--
-- Usa a mesma regra da view: só contam as doses já confirmadas ou omitidas
-- (dose pendente ainda pode ser tomada). Devolve NULL se não há dose resolvida
-- no período.
--
-- READS SQL DATA: avisa que a function só lê dados. Essa declaração é
-- necessária no MySQL 8 quando o log binário está ligado (padrão); sem ela o
-- CREATE FUNCTION pode dar o erro 1418.
-- ----------------------------------------------------------------------------
DELIMITER //

DROP FUNCTION IF EXISTS fn_percentual_adesao //

CREATE FUNCTION fn_percentual_adesao (
  p_paciente_id INT,
  p_data_inicio DATE,
  p_data_fim DATE
)
RETURNS DECIMAL(5,1)
READS SQL DATA
BEGIN
  DECLARE v_confirmado INT DEFAULT 0;
  DECLARE v_resolvido INT DEFAULT 0;

  -- Conta as doses confirmadas e as resolvidas (confirmadas + omitidas).
  -- COALESCE troca NULL por 0 quando o paciente não tem nenhum registro.
  -- O "+ INTERVAL 1 DAY" inclui o dia final inteiro (até 23:59:59).
  SELECT COALESCE(SUM(r.status = 'confirmado'), 0),
         COALESCE(SUM(r.status IN ('confirmado', 'omitido')), 0)
    INTO v_confirmado, v_resolvido
    FROM registro_ingestao r
    JOIN horario_medicamento h ON h.id = r.horario_medicamento_id
    JOIN medicamento m ON m.id = h.medicamento_id
   WHERE m.paciente_id = p_paciente_id
     AND r.data_hora_prevista >= p_data_inicio
     AND r.data_hora_prevista < p_data_fim + INTERVAL 1 DAY;

  -- Evita divisão por zero
  IF v_resolvido = 0 THEN
    RETURN NULL;
  END IF;

  RETURN ROUND(100 * v_confirmado / v_resolvido, 1);
END //

DELIMITER ;

-- Testes da function:
-- Adesão de João (id 2) em fevereiro de 2025 (2 confirmadas e 1 omitida => 66.7):
SELECT fn_percentual_adesao(2, '2025-02-01', '2025-02-28') AS adesao_fevereiro;

-- Usada dentro de um SELECT com junção, listando todos os pacientes:
SELECT u.nome AS paciente,
       fn_percentual_adesao(p.id, '2025-02-01', '2025-02-28') AS adesao_fevereiro
  FROM paciente p
  JOIN usuario u ON u.id = p.id;

-- ============================================================================
-- PARTE 2 — ÍNDICES
-- ============================================================================
-- Antes de criar índices novos: o banco já tem vários, criados sozinhos.
--   - PRIMARY KEY e UNIQUE criam índice (e-mail, CPF, CRM, e também
--     (medicamento_id, horario) e (horario_medicamento_id, data_hora_prevista));
--   - FOREIGN KEY cria índice na coluna se ainda não existir um que sirva.
-- Por isso NÃO criamos índice em horario_medicamento.medicamento_id nem em
-- registro_ingestao.horario_medicamento_id: já são o começo de um índice
-- UNIQUE. Também NÃO indexamos usuario.perfil: só tem 3 valores, e índice em
-- coluna com poucos valores diferentes quase nunca ajuda.
--
-- Nota: CREATE INDEX é DDL e faz COMMIT implícito, por isso os índices ficam
-- antes das transações (Parte 3).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Índice 1: doses pendentes que já passaram do horário.
-- Consulta típica: rotina que procura doses atrasadas para marcar como
-- omitidas e gerar alerta para o responsável (RF008, RF026):
--   WHERE status = 'pendente' AND data_hora_prevista < NOW()
-- A coluna da igualdade (status) vem primeiro e a do intervalo
-- (data_hora_prevista) depois, assim o banco vai direto nas doses pendentes
-- atrasadas, sem ler a tabela inteira.
-- ----------------------------------------------------------------------------
CREATE INDEX idx_registro_status_data
  ON registro_ingestao (status, data_hora_prevista);

-- ----------------------------------------------------------------------------
-- Índice 2: tratamentos de um paciente em andamento numa data.
-- Consulta típica: sp_medicamentos_do_dia, que filtra por paciente_id e pelo
-- período (data_inicio / data_fim). Como o paciente quase sempre aparece
-- junto com o período, um índice composto atende os dois filtros.
-- Ele também cobre o que o índice automático da chave estrangeira
-- paciente_id fazia; o banco pode descartar o automático depois.
-- ----------------------------------------------------------------------------
CREATE INDEX idx_medicamento_paciente_periodo
  ON medicamento (paciente_id, data_inicio, data_fim);

-- ----------------------------------------------------------------------------
-- Índice 3: fila de alertas ainda não enviados.
-- Consulta típica: o serviço de notificação busca os alertas pendentes de
-- envio, do mais antigo para o mais novo:
--   WHERE enviado = FALSE ORDER BY data_hora
-- Com (enviado, data_hora) o banco já encontra os não enviados na ordem
-- certa, sem precisar ordenar depois.
-- ----------------------------------------------------------------------------
CREATE INDEX idx_alerta_enviado_data
  ON alerta (enviado, data_hora);

-- Para conferir se um índice está sendo usado, rode o EXPLAIN antes da consulta
-- e olhe a coluna "key" (com poucos dados, o banco pode preferir ler a tabela
-- inteira, o que é normal):
--   EXPLAIN SELECT * FROM registro_ingestao
--    WHERE status = 'pendente' AND data_hora_prevista < NOW();
-- Para listar os índices de uma tabela:
--   SHOW INDEX FROM registro_ingestao;

-- ============================================================================
-- PARTE 3 — TRANSAÇÕES
-- ============================================================================
-- Uma transação agrupa vários comandos num bloco "tudo ou nada":
--   START TRANSACTION  -> começa o bloco (nada é gravado de forma definitiva);
--   COMMIT             -> confirma: todas as alterações passam a valer;
--   ROLLBACK           -> desfaz: o banco volta ao estado do START TRANSACTION.
-- Requer tabelas InnoDB (o padrão do MySQL 8 e do MariaDB 10.11).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Exemplo 1 (COMMIT): cadastrar medicamento + horários de forma atômica
-- (RF004, RF005). O medicamento só faz sentido com seus horários; se um dos
-- INSERTs falhar (por exemplo, pela trigger de horário em conflito), nada
-- deve ficar gravado pela metade.
-- ----------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO medicamento (paciente_id, nome, dosagem, data_inicio, data_fim, observacao)
VALUES (2, 'Captopril', '25 mg', '2025-02-02', '2025-08-02', 'Tomar com água');

-- LAST_INSERT_ID() devolve o id gerado pelo último INSERT: assim não
-- precisamos "adivinhar" o id do medicamento novo.
SET @novo_medicamento = LAST_INSERT_ID();

INSERT INTO horario_medicamento (medicamento_id, horario) VALUES
  (@novo_medicamento, '10:00:00'),
  (@novo_medicamento, '22:00:00');

COMMIT;

-- Conferindo: o medicamento e seus dois horários foram gravados.
SELECT m.nome, m.dosagem, h.horario
  FROM medicamento m
  JOIN horario_medicamento h ON h.medicamento_id = m.id
 WHERE m.id = @novo_medicamento
 ORDER BY h.horario;

-- ----------------------------------------------------------------------------
-- Exemplo 2 (ROLLBACK): desfazer um cadastro.
-- Aqui o ROLLBACK é chamado de propósito, só para mostrar o efeito: dentro da
-- transação o medicamento existe, depois do ROLLBACK ele some.
-- (Observação: o contador AUTO_INCREMENT não volta atrás; o id usado fica
-- "pulado", o que é normal.)
-- ----------------------------------------------------------------------------
START TRANSACTION;

INSERT INTO medicamento (paciente_id, nome, dosagem, data_inicio)
VALUES (2, 'Medicamento de teste', '10 mg', '2025-02-02');

SET @id_teste = LAST_INSERT_ID();

INSERT INTO horario_medicamento (medicamento_id, horario)
VALUES (@id_teste, '23:00:00');

-- Dentro da transação o registro existe (retorna 1):
SELECT COUNT(*) AS existe_antes_do_rollback
  FROM medicamento WHERE id = @id_teste;

ROLLBACK;

-- Depois do ROLLBACK ele não existe mais (retorna 0):
SELECT COUNT(*) AS existe_depois_do_rollback
  FROM medicamento WHERE id = @id_teste;

-- No uso real, o ROLLBACK é chamado quando algo dá errado. Exemplo (deixado
-- comentado porque o erro da trigger interromperia este script): tentar
-- cadastrar um medicamento às 08:00, horário que João já usa.
--   START TRANSACTION;
--   INSERT INTO medicamento (paciente_id, nome, dosagem, data_inicio)
--   VALUES (2, 'Outro remédio', '5 mg', '2025-02-02');
--   INSERT INTO horario_medicamento (medicamento_id, horario)
--   VALUES (LAST_INSERT_ID(), '08:00:00');  -- erro: horário em conflito
--   ROLLBACK;  -- o medicamento não fica órfão, sem horários

-- ----------------------------------------------------------------------------
-- Exemplo 3 (COMMIT): registrar a confirmação + cancelar o alerta pendente
-- (RF007, RF008, RF019). Se o paciente confirmou a dose, o alerta ainda não
-- enviado ao responsável perde o sentido. As duas ações precisam acontecer
-- juntas: confirmar sem cancelar o alerta mandaria um aviso falso ao
-- responsável; cancelar o alerta sem confirmar a dose perderia o registro.
-- Usa o registro 5 e o alerta não enviado criados no 03_dados_exemplo.sql.
-- Se a procedure der erro (registro já confirmado, por exemplo), a conexão
-- encerra sem COMMIT e o MySQL/MariaDB desfaz a transação sozinho.
-- ----------------------------------------------------------------------------
START TRANSACTION;

-- 1) marca a dose como confirmada (usa a procedure do arquivo 02)
CALL sp_registrar_confirmacao(5);

-- 2) cancela (apaga) os alertas dessa dose que ainda não foram enviados;
--    alertas já enviados continuam no histórico
DELETE FROM alerta
 WHERE registro_ingestao_id = 5
   AND enviado = FALSE;

COMMIT;

-- Conferindo: o registro 5 está confirmado e não há mais alerta pendente dele.
SELECT id, status, data_hora_confirmacao
  FROM registro_ingestao WHERE id = 5;

SELECT COUNT(*) AS alertas_pendentes_do_registro_5
  FROM alerta WHERE registro_ingestao_id = 5 AND enviado = FALSE;

-- Adesão depois das alterações (3 confirmadas e 1 omitida => 75.0):
SELECT fn_percentual_adesao(2, '2025-02-01', '2025-02-28') AS adesao_fevereiro;
