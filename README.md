# MediControl — Controle de Medicamentos para Idosos

Banco de dados do **MediControl**, aplicativo de controle de medicamentos para idosos: o responsável cadastra os medicamentos, horários e doses do paciente, o paciente confirma a ingestão no horário certo e o responsável é alertado caso não haja confirmação. Projeto do 2º semestre de Engenharia de Software (UMC), disciplina de Banco de Dados.

## Funcionalidades

### Já implementado (banco de dados)

- **Usuários com perfis**: cadastro de paciente, responsável e médico, com login e autenticação.
- **Pacientes**: nome, CPF e data de nascimento; o paciente é cadastrado pelo responsável e não pode editar ou excluir os próprios dados.
- **Responsáveis**: nome, CPF, e-mail e telefone; um responsável pode acompanhar um ou mais pacientes.
- **Médicos**: nome, e-mail, telefone e CRM; um médico acompanha um ou mais pacientes sob sua supervisão.
- **Medicamentos**: nome, dosagem e período do tratamento (data de início e data de fim) por paciente.
- **Horários**: cada medicamento pode ter vários horários no dia.
- **Registro de ingestão**: cada horário previsto gera um registro, que fica como pendente até o paciente confirmar a ingestão (com data e hora) ou ser marcado como omitido.
- **Alertas**: alerta registrado para o responsável quando o paciente não confirma a ingestão no prazo, por push ou WhatsApp.
- **Histórico de medicação**: view com cada ingestão prevista, medicamento, dose, horário, status e confirmação.
- **Adesão ao tratamento**: view com total previsto, total confirmado, total omitido, total pendente e percentual de adesão por paciente (o percentual só considera doses confirmadas ou omitidas; dose pendente ainda pode ser tomada).
- **Confirmação de ingestão**: procedure que marca o medicamento como tomado, registrando data e hora (gera erro se o registro não existir ou já estiver resolvido).
- **Medicamentos do dia**: procedure que lista os medicamentos de um paciente em uma data, com horário, dose e status, só de tratamentos vigentes na data.
- **Percentual de adesão por período**: function que devolve a adesão de um paciente entre duas datas, para usar dentro de qualquer consulta.
- **Índices**: para doses pendentes atrasadas, tratamentos vigentes do paciente e fila de alertas não enviados.
- **Transações**: exemplos comentados de cadastro atômico de medicamento com horários, rollback e confirmação de dose com cancelamento do alerta pendente.

### Planejado (aplicativo — fora do escopo deste repositório de banco de dados)

- **Aplicativo móvel (Flutter)**: telas do paciente, do responsável e do médico, conforme o documento do projeto.
- **Notificações push (Firebase Cloud Messaging)**: lembrete ao paciente no horário do medicamento.
- **Alertas por WhatsApp (Twilio)**: aviso ao responsável em caso de omissão.
- **Modo offline com SQLite**: consulta e confirmação sem internet, com sincronização quando a conexão voltar.
- **Autenticação multifator (MFA)** para médicos e responsáveis.

## Tecnologias utilizadas

- **MySQL 8** (testado em MariaDB 10.11, compatível com a sintaxe usada)
- **SQL**: DDL (criação das tabelas e restrições), DML (inserção e alteração de dados), DQL (consultas, junções e views) e stored procedures, functions e triggers
- **Modelo Entidade-Relacionamento (MER)** mapeado para o modelo relacional, com normalização

## Estrutura do projeto

```text
medicontrol/
├── sql/
│   ├── 01_criacao_tabelas.sql            # cria o banco medicontrol, as tabelas, as restrições e as triggers
│   ├── 02_views_procedures.sql           # views de histórico e adesão, procedures de confirmação e do dia
│   ├── 03_dados_exemplo.sql              # dados fictícios de exemplo e consultas para testar o banco
│   └── 04_funcoes_indices_transacoes.sql # function de adesão por período, índices e exemplos de transação
└── README.md
```

## Pré-requisitos

- **MySQL 8** instalado e em execução

## Como executar

```bash
# Acesse a pasta do projeto
cd medicontrol

# Crie o banco de dados, as tabelas e a trigger
mysql -u root -p < sql/01_criacao_tabelas.sql

# Crie as views e as procedures
mysql -u root -p < sql/02_views_procedures.sql

# Insira os dados de exemplo (opcional)
mysql -u root -p < sql/03_dados_exemplo.sql

# Crie a function e os índices e rode os exemplos de transação (opcional)
mysql -u root -p < sql/04_funcoes_indices_transacoes.sql
```

Depois, para testar o banco:

```sql
-- Histórico de medicação do paciente
SELECT * FROM vw_historico_medicacao;

-- Adesão ao tratamento
SELECT * FROM vw_adesao_paciente;

-- Medicamentos do dia (paciente 2, dia 01/02/2025)
CALL sp_medicamentos_do_dia(2, '2025-02-01');

-- Confirmar uma ingestão pendente
CALL sp_registrar_confirmacao(4);

-- Percentual de adesão do paciente 2 em fevereiro de 2025
SELECT fn_percentual_adesao(2, '2025-02-01', '2025-02-28');
```

## Modelo de dados

| Tabela | Colunas |
|---|---|
| `usuario` | `id`, `nome`, `email` (único), `senha`, `perfil` (paciente, responsavel ou medico), `data_cadastro` |
| `paciente` | `id` (usuário), `cpf` (único), `data_nascimento` |
| `responsavel` | `id` (usuário), `cpf` (único), `telefone` |
| `medico` | `id` (usuário), `crm` (único), `telefone` |
| `paciente_responsavel` | `paciente_id`, `responsavel_id` |
| `medico_paciente` | `medico_id`, `paciente_id` |
| `medicamento` | `id`, `paciente_id`, `nome`, `dosagem`, `data_inicio`, `data_fim`, `observacao` |
| `horario_medicamento` | `id`, `medicamento_id`, `horario` |
| `registro_ingestao` | `id`, `horario_medicamento_id`, `data_hora_prevista`, `status` (pendente, confirmado ou omitido), `data_hora_confirmacao` |
| `alerta` | `id`, `registro_ingestao_id`, `responsavel_id`, `canal` (push ou whatsapp), `enviado`, `data_hora` |

## Regras de negócio

- A senha deve ter no mínimo 8 caracteres.
- Somente responsáveis ou médicos podem cadastrar, editar ou excluir medicamentos e horários de um paciente.
- Um paciente não pode ter dois medicamentos cadastrados para o mesmo horário (garantido por trigger).
- O sistema bloqueia medicamentos com data de início maior que a data de fim.
- O paciente confirma a ingestão até 15 minutos após o horário (regra do aplicativo; o banco registra a data e a hora da confirmação).

## Autor

Desenvolvido por **Beatriz Oliveira** — [beatrizjoliveira](https://github.com/beatrizjoliveira)
