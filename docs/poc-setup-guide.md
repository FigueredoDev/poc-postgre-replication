# Guia de Configuração e Execução da POC

**POC:** PostgreSQL 16.11 Streaming Replication com Docker  
**Versão:** 1.0  
**Data:** Dezembro 2024

---

## Índice

1. [Visão Geral](#1-visão-geral)
2. [Pré-requisitos](#2-pré-requisitos)
3. [Arquitetura](#3-arquitetura)
4. [Estrutura de Arquivos](#4-estrutura-de-arquivos)
5. [Guia de Início Rápido](#5-guia-de-início-rápido)
6. [Comandos do Makefile](#6-comandos-do-makefile)
7. [Validação da Replicação](#7-validação-da-replicação)
8. [Carregando Dados de Teste](#8-carregando-dados-de-teste)
9. [Conexão com Power BI](#9-conexão-com-power-bi)
10. [Troubleshooting](#10-troubleshooting)
11. [Limpeza do Ambiente](#11-limpeza-do-ambiente)

---

## 1. Visão Geral

Esta POC demonstra a implementação de **Streaming Replication** do PostgreSQL 16.11 usando Docker, simulando a arquitetura proposta para segregar cargas OLTP (aplicação) e OLAP (Power BI/relatórios).

### Objetivos

- Validar a configuração de replicação assíncrona
- Testar latência de replicação (quase tempo real)
- Verificar isolamento de carga entre Master e Réplica
- Confirmar que a Réplica é somente leitura (Hot Standby)

---

## 2. Pré-requisitos

### Software Necessário

- **Docker** versão 20.10 ou superior
- **Docker Compose** versão 2.0 ou superior
- **Make** (geralmente pré-instalado em Linux/macOS)

### Verificar Instalação

```bash
docker --version
docker-compose --version
make --version
```

### Recursos de Sistema

- **RAM:** Mínimo 2GB disponível
- **Disco:** Mínimo 1GB livre
- **Portas:** 5432 e 5433 disponíveis

---

## 3. Arquitetura

```
┌─────────────────────────────────────────────────────────────────┐
│                    Docker Network: pg_replication_net           │
│                                                                 │
│   ┌─────────────────────┐         ┌─────────────────────┐      │
│   │     pg_master       │         │     pg_replica      │      │
│   │   PostgreSQL 16.11    │  WAL    │   PostgreSQL 16.11    │      │
│   │      R/W            │ ──────► │    Read-Only        │      │
│   │   Port: 5432        │ Stream  │   Port: 5433        │      │
│   └─────────────────────┘         └─────────────────────┘      │
│            ▲                               ▲                    │
└────────────│───────────────────────────────│────────────────────┘
             │                               │
    ┌────────┴────────┐             ┌────────┴────────┐
    │   Aplicação     │             │    Power BI     │
    │  (Leitura/      │             │   (Somente      │
    │   Escrita)      │             │    Leitura)     │
    └─────────────────┘             └─────────────────┘
```

### Componentes

| Componente | Porta | Função              | Tipo de Acesso  |
| ---------- | ----- | ------------------- | --------------- |
| pg_master  | 5432  | Banco principal     | Leitura/Escrita |
| pg_replica | 5433  | Réplica Hot Standby | Somente Leitura |

---

## 4. Estrutura de Arquivos

```
voz-postgre-replica/
├── docker-compose.yml      # Orquestração dos containers
├── Makefile                # Comandos simplificados
├── master/
│   ├── Dockerfile          # Imagem do Master
│   ├── postgresql.conf     # Configuração do Master
│   ├── pg_hba.conf         # Autenticação
│   └── init-master.sh      # Script de inicialização
├── replica/
│   ├── Dockerfile          # Imagem da Réplica
│   └── setup-replica.sh    # Script de setup
├── scripts/
│   ├── check-replication.sh # Verificação automática
│   └── test-data.sql       # Dados de exemplo
├── docs/
│   └── poc-setup-guide.md  # Este documento
└── problem-doc.md          # Contexto do problema
```

---

## 5. Guia de Início Rápido

### Passo 1: Clonar/Acessar o Projeto

```bash
cd /home/hyperx/Poc/voz-postgre-replica
```

### Passo 2: Iniciar os Containers

```bash
make up
```

Aguarde aproximadamente 20-30 segundos para:

1. Build das imagens Docker
2. Inicialização do Master
3. Clonagem do Master para a Réplica (pg_basebackup)
4. Início da replicação

### Passo 3: Verificar Status

```bash
make status
```

Saída esperada:

```
--- Verificando no Master (pg_stat_replication) ---
 ip_replica |  usuario   |   state   | sync_state | lag_mb
------------+------------+-----------+------------+--------
 172.x.x.x  | replicator | streaming | async      |   0.00

--- Verificando modo da Réplica ---
 pg_is_in_recovery
-------------------
 t
```

### Passo 4: Testar Replicação

```bash
# Inserir dados no Master
make test-insert

# Aguardar 1-2 segundos

# Verificar dados na Réplica
make test-read
```

---

## 6. Comandos do Makefile

### Gerenciamento de Containers

| Comando             | Descrição                   |
| ------------------- | --------------------------- |
| `make up`           | Inicia todos os containers  |
| `make down`         | Para os containers          |
| `make logs`         | Mostra logs em tempo real   |
| `make logs-master`  | Logs apenas do Master       |
| `make logs-replica` | Logs apenas da Réplica      |
| `make clean`        | Remove containers E volumes |
| `make rebuild`      | Reconstrói tudo do zero     |

### Verificação e Testes

| Comando                   | Descrição                 |
| ------------------------- | ------------------------- |
| `make status`             | Status da replicação      |
| `make test-insert`        | Insere dados de teste     |
| `make test-read`          | Lê dados da Réplica       |
| `make test-write-replica` | Testa bloqueio de escrita |
| `make test-full`          | Executa todos os testes   |

### Acesso Interativo

| Comando              | Descrição       |
| -------------------- | --------------- |
| `make shell-master`  | psql no Master  |
| `make shell-replica` | psql na Réplica |

---

## 7. Validação da Replicação

### Script Automático

Execute o script de verificação completa:

```bash
./scripts/check-replication.sh
```

### Verificação Manual

#### No Master - Status da Replicação

```sql
SELECT
    client_addr AS ip_replica,
    usename AS usuario,
    state,
    sync_state,
    (pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))::float / 1024 / 1024 as lag_mb
FROM pg_stat_replication;
```

#### Na Réplica - Confirmar Modo Standby

```sql
SELECT pg_is_in_recovery();
-- Resultado esperado: t (true)
```

#### Teste de Escrita na Réplica (deve falhar)

```sql
INSERT INTO test_replication (message) VALUES ('teste');
-- Erro esperado: cannot execute INSERT in a read-only transaction
```

---

## 8. Carregando Dados de Teste

### Dados Básicos (já incluídos)

A tabela `test_replication` é criada automaticamente com dados iniciais.

### Dados Avançados (cenário Power BI)

Para simular um cenário mais realista com produtos, vendas e métricas:

```bash
# Conectar ao Master
make shell-master

# Executar o script de dados de teste
\i /scripts/test-data.sql
```

Ou via linha de comando:

```bash
docker exec -i pg_master psql -U postgres -d app_database < scripts/test-data.sql
```

### Tabelas Criadas

| Tabela        | Descrição            | Registros |
| ------------- | -------------------- | --------- |
| products      | Catálogo de produtos | 10        |
| sales         | Transações de venda  | 15        |
| daily_metrics | Métricas agregadas   | 8         |

---

## 9. Conexão com Power BI

### Parâmetros de Conexão

Para conectar o Power BI à **Réplica** (recomendado para relatórios):

| Parâmetro | Valor                              |
| --------- | ---------------------------------- |
| Server    | `localhost` (ou IP do host Docker) |
| Port      | `5433`                             |
| Database  | `app_database`                     |
| Username  | `postgres`                         |
| Password  | `postgres`                         |

### Power BI Desktop

1. Abra Power BI Desktop
2. Obter Dados → PostgreSQL
3. Preencha os parâmetros acima
4. Selecione as tabelas desejadas
5. Configure atualização automática conforme necessidade

### Query de Exemplo para Relatórios

```sql
-- Relatório de vendas por produto (executar na réplica)
SELECT
    p.name as produto,
    SUM(s.quantity) as quantidade_vendida,
    SUM(s.total_price) as receita_total,
    AVG(s.total_price / s.quantity) as preco_medio
FROM sales s
JOIN products p ON s.product_id = p.id
GROUP BY p.id, p.name
ORDER BY receita_total DESC;
```

---

## 10. Troubleshooting

### Problema: Réplica não conecta ao Master

**Sintoma:** `make status` não mostra réplicas conectadas

**Soluções:**

1. Verificar se o Master está saudável: `docker logs pg_master`
2. Verificar logs da Réplica: `docker logs pg_replica`
3. Reconstruir ambiente: `make rebuild`

### Problema: Lag de replicação alto

**Sintoma:** `lag_mb` mostra valores altos

**Causas Possíveis:**

- Muitas escritas no Master
- Rede lenta entre containers
- Réplica sobrecarregada com queries

**Soluções:**

1. Verificar uso de CPU/memória dos containers
2. Aumentar `wal_keep_size` no Master

### Problema: Erro de permissão ao executar scripts

```bash
chmod +x scripts/check-replication.sh
```

### Problema: Porta já em uso

```bash
# Verificar o que está usando as portas
sudo lsof -i :5432
sudo lsof -i :5433

# Parar containers anteriores
make clean
```

### Logs Úteis para Debug

```bash
# Ver logs em tempo real
make logs

# Logs específicos do Master
docker logs pg_master --tail 50

# Logs específicos da Réplica
docker logs pg_replica --tail 50
```

---

## 11. Limpeza do Ambiente

### Parar Containers (mantém volumes)

```bash
make down
```

### Remover Tudo (containers + volumes)

```bash
make clean
```

### Reconstruir do Zero

```bash
make rebuild
```

---

## Notas Importantes

1. **Ambiente de POC:** Esta configuração é para testes. Para produção, considere:

   - Senhas mais fortes
   - SSL/TLS habilitado
   - Backup automatizado
   - Monitoramento (pg_stat_statements, etc.)

2. **Replicação Assíncrona:** Por padrão, a replicação é assíncrona. Pode haver um pequeno delay (geralmente < 1 segundo) entre escrita no Master e disponibilidade na Réplica.

3. **Failover:** Esta POC não implementa failover automático. Para alta disponibilidade, considere ferramentas como Patroni ou pgpool-II.

---

## Referências

- [PostgreSQL 16 Documentation - Streaming Replication](https://www.postgresql.org/docs/16/warm-standby.html)
- [PostgreSQL 16 Documentation - Hot Standby](https://www.postgresql.org/docs/16/hot-standby.html)
- [Docker PostgreSQL Official Image](https://hub.docker.com/_/postgres)
