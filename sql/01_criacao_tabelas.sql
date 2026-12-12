-- ============================================================================
-- MediControl — Banco de dados (MySQL 8 / MariaDB 10.11)
-- Controle de medicamentos para idosos
-- Projeto do 2º semestre de Engenharia de Software (UMC)
-- Disciplina: Banco de Dados
-- Baseado no documento do projeto MediControl
-- ============================================================================
-- Como executar (nesta ordem):
--   mysql -u root -p < 01_criacao_tabelas.sql
--   mysql -u root -p < 02_views_procedures.sql
--   mysql -u root -p < 03_dados_exemplo.sql
--   mysql -u root -p < 04_funcoes_indices_transacoes.sql
--
-- Para recomeçar do zero (apaga tudo), rode antes:
--   DROP DATABASE IF EXISTS medicontrol;
-- ============================================================================

CREATE DATABASE IF NOT EXISTS medicontrol
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_unicode_ci;

USE medicontrol;

-- ----------------------------------------------------------------------------
-- Usuários do sistema: paciente, responsável ou médico (RF001, RF002)
-- Regra de negócio: senha com no mínimo 8 caracteres.
-- Observação: na aplicação real, a senha deve ser guardada como hash
-- (nunca em texto puro). Nesse caso, o CHECK de tamanho abaixo não vale
-- para o hash: o mínimo de 8 caracteres deve ser conferido na aplicação,
-- antes de gerar o hash.
-- ----------------------------------------------------------------------------
CREATE TABLE usuario (
  id INT AUTO_INCREMENT PRIMARY KEY,
  nome VARCHAR(100) NOT NULL,
  email VARCHAR(100) NOT NULL UNIQUE,
  senha VARCHAR(255) NOT NULL,
  perfil VARCHAR(15) NOT NULL,
  data_cadastro DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK (perfil IN ('paciente', 'responsavel', 'medico')),
  CHECK (CHAR_LENGTH(senha) >= 8)
);

-- ----------------------------------------------------------------------------
-- Paciente (RF116): nome e e-mail estão em usuario; aqui ficam CPF e
-- data de nascimento. O paciente é cadastrado pelo responsável (RF016,
-- RNF050) e não pode editar ou excluir os próprios dados (RNF053).
-- ----------------------------------------------------------------------------
CREATE TABLE paciente (
  id INT PRIMARY KEY,
  cpf VARCHAR(14) NOT NULL UNIQUE,
  data_nascimento DATE NOT NULL,
  FOREIGN KEY (id) REFERENCES usuario (id)
);

-- ----------------------------------------------------------------------------
-- Responsável / cuidador (RF118, RF024): nome e e-mail estão em usuario;
-- aqui ficam CPF e telefone.
-- ----------------------------------------------------------------------------
CREATE TABLE responsavel (
  id INT PRIMARY KEY,
  cpf VARCHAR(14) NOT NULL UNIQUE,
  telefone VARCHAR(20),
  FOREIGN KEY (id) REFERENCES usuario (id)
);

-- ----------------------------------------------------------------------------
-- Médico (RF117, RF021): nome e e-mail estão em usuario; aqui ficam
-- CRM e telefone.
-- ----------------------------------------------------------------------------
CREATE TABLE medico (
  id INT PRIMARY KEY,
  crm VARCHAR(20) NOT NULL UNIQUE,
  telefone VARCHAR(20),
  FOREIGN KEY (id) REFERENCES usuario (id)
);

-- ----------------------------------------------------------------------------
-- Vínculo entre paciente e responsável (RF003, RF014, RF118):
-- um responsável pode acompanhar um ou mais pacientes.
-- ----------------------------------------------------------------------------
CREATE TABLE paciente_responsavel (
  paciente_id INT NOT NULL,
  responsavel_id INT NOT NULL,
  PRIMARY KEY (paciente_id, responsavel_id),
  FOREIGN KEY (paciente_id) REFERENCES paciente (id),
  FOREIGN KEY (responsavel_id) REFERENCES responsavel (id)
);

-- ----------------------------------------------------------------------------
-- Vínculo entre médico e paciente (RF015, RF117): um médico acompanha
-- um ou mais pacientes sob sua supervisão.
-- ----------------------------------------------------------------------------
CREATE TABLE medico_paciente (
  medico_id INT NOT NULL,
  paciente_id INT NOT NULL,
  PRIMARY KEY (medico_id, paciente_id),
  FOREIGN KEY (medico_id) REFERENCES medico (id),
  FOREIGN KEY (paciente_id) REFERENCES paciente (id)
);

-- ----------------------------------------------------------------------------
-- Medicamento (RF004, RF005): nome, dosagem e período do tratamento.
-- Regra de negócio: a data de início não pode ser maior que a data de fim.
-- ----------------------------------------------------------------------------
CREATE TABLE medicamento (
  id INT AUTO_INCREMENT PRIMARY KEY,
  paciente_id INT NOT NULL,
  nome VARCHAR(100) NOT NULL,
  dosagem VARCHAR(50) NOT NULL,
  data_inicio DATE NOT NULL,
  data_fim DATE,
  observacao VARCHAR(255),
  FOREIGN KEY (paciente_id) REFERENCES paciente (id),
  CHECK (data_fim IS NULL OR data_inicio <= data_fim)
);

-- ----------------------------------------------------------------------------
-- Horários de cada medicamento (RF005): um medicamento pode ter vários
-- horários no dia (ex.: 08:00 e 20:00).
-- ----------------------------------------------------------------------------
CREATE TABLE horario_medicamento (
  id INT AUTO_INCREMENT PRIMARY KEY,
  medicamento_id INT NOT NULL,
  horario TIME NOT NULL,
  FOREIGN KEY (medicamento_id) REFERENCES medicamento (id),
  UNIQUE (medicamento_id, horario)
);

-- ----------------------------------------------------------------------------
-- Registro de ingestão (RF009, RF010, RF019): cada horário previsto gera
-- um registro, que fica como pendente até o paciente confirmar a ingestão
-- (com data e hora) ou ser marcado como omitido.
-- A data de confirmação só existe quando o status é 'confirmado', e não
-- pode haver dois registros para o mesmo horário previsto (senão as
-- consultas duplicariam a dose e a adesão ficaria distorcida).
-- ----------------------------------------------------------------------------
CREATE TABLE registro_ingestao (
  id INT AUTO_INCREMENT PRIMARY KEY,
  horario_medicamento_id INT NOT NULL,
  data_hora_prevista DATETIME NOT NULL,
  status VARCHAR(15) NOT NULL DEFAULT 'pendente',
  data_hora_confirmacao DATETIME,
  FOREIGN KEY (horario_medicamento_id) REFERENCES horario_medicamento (id),
  UNIQUE (horario_medicamento_id, data_hora_prevista),
  CHECK (status IN ('pendente', 'confirmado', 'omitido')),
  CHECK (
    (status = 'confirmado' AND data_hora_confirmacao IS NOT NULL)
    OR (status <> 'confirmado' AND data_hora_confirmacao IS NULL)
  )
);

-- ----------------------------------------------------------------------------
-- Alerta ao responsável (RF008, RF026): registrado quando o paciente não
-- confirma a ingestão no prazo; pode ser enviado por push ou WhatsApp.
-- ----------------------------------------------------------------------------
CREATE TABLE alerta (
  id INT AUTO_INCREMENT PRIMARY KEY,
  registro_ingestao_id INT,
  responsavel_id INT NOT NULL,
  canal VARCHAR(15) NOT NULL,
  enviado BOOLEAN NOT NULL DEFAULT FALSE,
  data_hora DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (registro_ingestao_id) REFERENCES registro_ingestao (id),
  FOREIGN KEY (responsavel_id) REFERENCES responsavel (id),
  CHECK (canal IN ('push', 'whatsapp'))
);

-- ----------------------------------------------------------------------------
-- Trigger: regra de negócio — um paciente não pode ter dois medicamentos
-- cadastrados para o mesmo horário (evita conflito de notificações e
-- sobrecarga de medicamentos). Vale para inclusão e para alteração.
-- ----------------------------------------------------------------------------
DELIMITER //

CREATE TRIGGER trg_horario_sem_conflito_insert
BEFORE INSERT ON horario_medicamento
FOR EACH ROW
BEGIN
  DECLARE v_paciente INT;
  DECLARE v_conflito INT;
  SELECT paciente_id INTO v_paciente
    FROM medicamento WHERE id = NEW.medicamento_id;
  SELECT COUNT(*) INTO v_conflito
    FROM horario_medicamento h
    JOIN medicamento m ON m.id = h.medicamento_id
   WHERE m.paciente_id = v_paciente
     AND h.horario = NEW.horario;
  IF v_conflito > 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Paciente já possui outro medicamento neste horário';
  END IF;
END //

CREATE TRIGGER trg_horario_sem_conflito_update
BEFORE UPDATE ON horario_medicamento
FOR EACH ROW
BEGIN
  DECLARE v_paciente INT;
  DECLARE v_conflito INT;
  SELECT paciente_id INTO v_paciente
    FROM medicamento WHERE id = NEW.medicamento_id;
  SELECT COUNT(*) INTO v_conflito
    FROM horario_medicamento h
    JOIN medicamento m ON m.id = h.medicamento_id
   WHERE m.paciente_id = v_paciente
     AND h.horario = NEW.horario
     AND h.id <> NEW.id;
  IF v_conflito > 0 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Paciente já possui outro medicamento neste horário';
  END IF;
END //

DELIMITER ;
