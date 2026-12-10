-- ============================================================================
-- MediControl — Dados de exemplo (MySQL 8)
-- Dados fictícios, só para testar o banco. Execute depois de
-- 01_criacao_tabelas.sql e 02_views_procedures.sql:
--   mysql -u root -p < 03_dados_exemplo.sql
-- ============================================================================

USE medicontrol;

-- Usuários: 1 responsável, 1 paciente e 1 médico
INSERT INTO usuario (nome, email, senha, perfil) VALUES
  ('Ana Souza', 'ana.souza@exemplo.com', 'senha123', 'responsavel'),
  ('João da Silva', 'joao.silva@exemplo.com', 'senha123', 'paciente'),
  ('Carla Mendes', 'carla.mendes@exemplo.com', 'senha123', 'medico');

INSERT INTO responsavel (id, cpf, telefone)
VALUES (1, '123.456.789-00', '(11) 99999-0001');

INSERT INTO paciente (id, cpf, data_nascimento)
VALUES (2, '987.654.321-00', '1948-05-12');

INSERT INTO medico (id, crm, telefone)
VALUES (3, '123456-SP', '(11) 98888-0002');

-- Vínculos: Ana é responsável por João; Dra. Carla acompanha João
INSERT INTO paciente_responsavel (paciente_id, responsavel_id) VALUES (2, 1);
INSERT INTO medico_paciente (medico_id, paciente_id) VALUES (3, 2);

-- Medicamentos de João
INSERT INTO medicamento (paciente_id, nome, dosagem, data_inicio, data_fim) VALUES
  (2, 'Losartana', '50 mg', '2025-01-10', '2025-07-10'),
  (2, 'Metformina', '850 mg', '2025-01-10', '2025-07-10');

-- Horários: Losartana às 08:00 e às 20:00; Metformina às 12:00
-- (a trigger impede dois medicamentos no mesmo horário para o paciente)
INSERT INTO horario_medicamento (medicamento_id, horario) VALUES
  (1, '08:00:00'),
  (1, '20:00:00'),
  (2, '12:00:00');

-- Ingestões do dia 01/02/2025: duas confirmadas e uma omitida
INSERT INTO registro_ingestao (horario_medicamento_id, data_hora_prevista, status, data_hora_confirmacao) VALUES
  (1, '2025-02-01 08:00:00', 'confirmado', '2025-02-01 08:03:00'),
  (3, '2025-02-01 12:00:00', 'confirmado', '2025-02-01 12:05:00'),
  (2, '2025-02-01 20:00:00', 'omitido', NULL);

-- Alerta enviado à responsável pela omissão das 20:00
INSERT INTO alerta (registro_ingestao_id, responsavel_id, canal, enviado)
VALUES (3, 1, 'push', TRUE);

-- ----------------------------------------------------------------------------
-- Exemplos de consulta para testar o banco:
-- ----------------------------------------------------------------------------
-- Histórico de medicação do paciente:
--   SELECT * FROM vw_historico_medicacao;
-- Adesão ao tratamento:
--   SELECT * FROM vw_adesao_paciente;
-- Medicamentos do dia:
--   CALL sp_medicamentos_do_dia(2, '2025-02-01');
-- Confirmar uma ingestão pendente:
--   CALL sp_registrar_confirmacao(3);
