# Guia de Implementação - Réplica de Leitura PostgreSQL 16.11 em Produção

**Versão:** PostgreSQL 16.11  
**Objetivo:** Criar réplica de leitura (Hot Standby) de banco de produção existente  
**Data:** Janeiro 2026

---

## Índice

1. [Decisão de Arquitetura](#1-decisão-de-arquitetura)
2. [Pré-requisitos](#2-pré-requisitos)
3. [Preparação do Servidor Principal](#3-preparação-do-servidor-principal)
4. [Preparação do Servidor Réplica](#4-preparação-do-servidor-réplica)
5. [Configuração do Usuário de Leitura](#5-configuração-do-usuário-de-leitura)
6. [Validação e Monitoramento](#6-validação-e-monitoramento)
7. [Troubleshooting](#7-troubleshooting)
8. [Manutenção e Boas Práticas](#8-manutenção-e-boas-práticas)

---

## 1. Decisão de Arquitetura

### ❓ Réplica no mesmo servidor ou servidor separado?

**RECOMENDAÇÃO: SERVIDOR SEPARADO** ✅

#### Por que servidor separado?

| Aspecto                  | Mesmo Servidor ❌                | Servidor Separado ✅               |
| ------------------------ | -------------------------------- | ---------------------------------- |
| **Performance**          | Compete por CPU, RAM, I/O        | Recursos dedicados                 |
| **Alta Disponibilidade** | Se o servidor cai, perde tudo    | Réplica pode virar master          |
| **Isolamento de Carga**  | Queries pesadas afetam o master  | Total isolamento                   |
| **Backup/DR**            | Sem redundância geográfica       | Pode estar em datacenter diferente |
| **Escalabilidade**       | Limitada ao hardware do servidor | Independente                       |
| **Custo**                | Menor (usa mesmo hardware)       | Maior (servidor adicional)         |

#### Quando considerar mesmo servidor? (Não recomendado)

- **Apenas para testes/desenvolvimento** (nunca produção)
- Orçamento extremamente limitado (risco alto)
- Carga analítica muito baixa

#### Configuração Recomendada para Produção

```
┌─────────────────────────────────────────────────────────────┐
│                                                             │
│  DATACENTER/REDE LOCAL                                      │
│                                                             │
│  ┌──────────────────────┐         ┌──────────────────────┐ │
│  │  SERVIDOR PRINCIPAL  │  WAL    │   SERVIDOR RÉPLICA   │ │
│  │                      │ Stream  │                      │ │
│  │  PostgreSQL 16.11    │ ──────► │  PostgreSQL 16.11    │ │
│  │  Master (R/W)        │         │  Standby (R/O)       │ │
│  │  Port: 5432          │         │  Port: 5432          │ │
│  │                      │         │                      │ │
│  │  CPU: Alta           │         │  CPU: Média/Alta     │ │
│  │  RAM: Alta           │         │  RAM: Alta           │ │
│  │  Disco: SSD NVMe     │         │  Disco: SSD NVMe     │ │
│  └──────────────────────┘         └──────────────────────┘ │
│           ▲                                 ▲               │
└───────────│─────────────────────────────────│───────────────┘
            │                                 │
    ┌───────┴─────────┐               ┌───────┴─────────┐
    │   Aplicação     │               │    Power BI     │
    │   (Escrita/     │               │   Analítico     │
    │    Leitura)     │               │  (Leitura)      │
    └─────────────────┘               └─────────────────┘
```

#### Especificações Recomendadas

**Servidor Réplica:**

- CPU: Mesma quantidade ou 70% do master (mínimo)
- RAM: Igual ou maior que o master
- Disco: Mesmo tamanho ou maior, SSD recomendado
- Rede: Conexão de baixa latência com o master (< 10ms ideal)

---

## 2. Pré-requisitos

### Checklist Antes de Começar

- [ ] Servidor adicional disponível com specs adequadas
- [ ] PostgreSQL 16.11 instalado em ambos os servidores (mesma versão)
- [ ] Conectividade de rede entre os servidores (porta 5432)
- [ ] Firewall configurado para permitir conexão
- [ ] Espaço em disco na réplica igual ou maior que o master
- [ ] Backup completo do banco principal (por segurança)
- [ ] Janela de manutenção agendada (recomendado, mas não obrigatório)
- [ ] Acesso root/sudo em ambos os servidores
- [ ] Credenciais do usuário postgres

### Verificar Versão do PostgreSQL

```bash
# Em ambos os servidores
psql --version
# Deve retornar: psql (PostgreSQL) 16.11
```

### Verificar Conectividade

```bash
# Do servidor réplica, testar conexão com o master
telnet <IP_MASTER> 5432
# ou
nc -zv <IP_MASTER> 5432
```

---

## 3. Preparação do Servidor Principal

### Passo 3.1: Criar Usuário de Replicação

Conecte ao banco principal como postgres:

```bash
sudo -u postgres psql
```

Execute:

```sql
-- Criar usuário específico para replicação
CREATE ROLE replicator WITH
    REPLICATION
    LOGIN
    ENCRYPTED PASSWORD 'senha_forte_replicacao_123';

-- Verificar criação
\du replicator
```

**⚠️ IMPORTANTE:** Guarde esta senha em local seguro. Você precisará dela na configuração da réplica.

### Passo 3.2: Configurar pg_hba.conf

Adicionar regra para permitir conexão do servidor réplica.

```bash
# Editar arquivo de autenticação
sudo nano /etc/postgresql/16/main/pg_hba.conf
```

Adicione esta linha **antes** das outras regras (substitua o IP):

```conf
# Permitir replicação do servidor réplica
# TYPE  DATABASE        USER            ADDRESS                 METHOD
host    replication     replicator      <IP_SERVIDOR_REPLICA>/32    scram-sha-256
```

**Exemplo prático:**

```conf
# Se o IP da réplica é 192.168.1.50
host    replication     replicator      192.168.1.50/32         scram-sha-256
```

Para redes privadas, pode usar a faixa completa:

```conf
# Rede interna 10.0.0.0/24
host    replication     replicator      10.0.0.0/24             scram-sha-256
```

### Passo 3.3: Configurar postgresql.conf

Editar arquivo de configuração principal:

```bash
sudo nano /etc/postgresql/16/main/postgresql.conf
```

Ajustar os seguintes parâmetros:

```conf
# ========== CONFIGURAÇÃO DE REPLICAÇÃO ==========

# Nível de log para suportar replicação
wal_level = replica

# Número máximo de réplicas simultâneas (adicione margem)
max_wal_senders = 5

# Slots de replicação (recomendado para garantir que WALs não sejam removidos)
max_replication_slots = 5

# Quantidade de WAL a manter (em MB) - ajuste conforme volume de transações
wal_keep_size = 1024  # 1GB

# Permitir conexões durante recuperação (na réplica)
hot_standby = on

# Timeout de replicação
wal_sender_timeout = 60s

# ========== CONFIGURAÇÕES DE PERFORMANCE (OPCIONAL) ==========

# Checkpoint mais frequente reduz tempo de recuperação
checkpoint_timeout = 5min
max_wal_size = 2GB
min_wal_size = 1GB

# Melhor para análise de performance
shared_preload_libraries = 'pg_stat_statements'
```

**💡 Dica:** Faça backup do arquivo original antes de editar:

```bash
sudo cp /etc/postgresql/16/main/postgresql.conf /etc/postgresql/16/main/postgresql.conf.backup
```

### Passo 3.4: Reiniciar PostgreSQL no Master

```bash
# Verificar configuração antes de reiniciar
sudo -u postgres pg_config --configure

# Reiniciar serviço
sudo systemctl restart postgresql

# Verificar se subiu corretamente
sudo systemctl status postgresql

# Verificar logs em caso de erro
sudo tail -f /var/log/postgresql/postgresql-16-main.log
```

### Passo 3.5: Validar Configurações do Master

```bash
sudo -u postgres psql -c "SHOW wal_level;"
sudo -u postgres psql -c "SHOW max_wal_senders;"
sudo -u postgres psql -c "SELECT * FROM pg_replication_slots;"
```

---

## 4. Preparação do Servidor Réplica

### Passo 4.1: Parar PostgreSQL na Réplica

```bash
sudo systemctl stop postgresql
sudo systemctl status postgresql
```

### Passo 4.2: Limpar Diretório de Dados

**⚠️ ATENÇÃO:** Este comando apaga todos os dados existentes no servidor réplica!

```bash
# Fazer backup se houver dados importantes
sudo tar -czf /tmp/postgres_data_backup.tar.gz /var/lib/postgresql/16/main/

# Limpar diretório
sudo rm -rf /var/lib/postgresql/16/main/*

# Verificar que está vazio
ls -la /var/lib/postgresql/16/main/
```

### Passo 4.3: Executar Base Backup

Este passo copia todos os dados do master para a réplica via rede.

```bash
# Substituir <IP_MASTER> pelo IP real do servidor principal
sudo -u postgres pg_basebackup \
    -h <IP_MASTER> \
    -D /var/lib/postgresql/16/main \
    -U replicator \
    -P \
    -v \
    -R \
    -X stream \
    -C \
    -S replica_slot_1
```

**Parâmetros explicados:**

- `-h`: IP/hostname do servidor master
- `-D`: Diretório de destino (dados da réplica)
- `-U`: Usuário de replicação criado no passo 3.1
- `-P`: Mostra progresso
- `-v`: Modo verbose (detalhado)
- `-R`: Cria automaticamente configuração de replicação
- `-X stream`: Transmite WAL durante o backup
- `-C`: Cria slot de replicação automaticamente
- `-S`: Nome do slot de replicação

Quando solicitado, digite a senha do usuário `replicator`.

**⏱️ Tempo estimado:** Depende do tamanho do banco. Para 100GB pode levar de 30 min a 2 horas.

### Passo 4.4: Verificar Arquivos Criados

```bash
# Verificar que os dados foram copiados
sudo ls -lah /var/lib/postgresql/16/main/

# Deve existir o arquivo de sinal de standby
sudo ls -la /var/lib/postgresql/16/main/standby.signal

# Verificar configuração automática criada
sudo cat /var/lib/postgresql/16/main/postgresql.auto.conf
```

Você deve ver algo como:

```conf
primary_conninfo = 'user=replicator password=senha_forte_replicacao_123 host=<IP_MASTER> port=5432 sslmode=prefer'
primary_slot_name = 'replica_slot_1'
```

### Passo 4.5: Configurar postgresql.conf da Réplica (Opcional)

```bash
sudo nano /etc/postgresql/16/main/postgresql.conf
```

Garantir que estas configurações estão ativas:

```conf
# Permitir consultas de leitura durante replicação
hot_standby = on

# Feedback para o master sobre progresso
hot_standby_feedback = on

# Conflito de consultas vs replicação (máximo delay antes de cancelar query)
max_standby_streaming_delay = 30s

# Limite de conexões (ajuste conforme necessário)
max_connections = 100
```

### Passo 4.6: Iniciar PostgreSQL na Réplica

```bash
# Iniciar serviço
sudo systemctl start postgresql

# Verificar status
sudo systemctl status postgresql

# Habilitar inicialização automática
sudo systemctl enable postgresql

# Verificar logs
sudo tail -f /var/log/postgresql/postgresql-16-main.log
```

**✅ Sinal de sucesso nos logs:**

```
LOG:  started streaming WAL from primary at 0/3000000 on timeline 1
LOG:  database system is ready to accept read-only connections
```

---

## 5. Configuração do Usuário de Leitura

### Passo 5.1: Criar Usuário de Leitura no Master

Este usuário será usado pelo Power BI e outras ferramentas analíticas.

```sql
-- Conectar ao master
sudo -u postgres psql

-- Criar usuário de leitura
CREATE ROLE analista_bi WITH
    LOGIN
    ENCRYPTED PASSWORD 'senha_forte_bi_2024';

-- Conceder permissão de conexão ao banco
GRANT CONNECT ON DATABASE seu_banco_producao TO analista_bi;

-- Conectar ao banco específico
\c seu_banco_producao

-- Conceder acesso de leitura ao schema público
GRANT USAGE ON SCHEMA public TO analista_bi;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO analista_bi;

-- Garantir que futuras tabelas também terão permissão
ALTER DEFAULT PRIVILEGES IN SCHEMA public
    GRANT SELECT ON TABLES TO analista_bi;

-- Se tiver outros schemas, repetir para cada um
GRANT USAGE ON SCHEMA analytics TO analista_bi;
GRANT SELECT ON ALL TABLES IN SCHEMA analytics TO analista_bi;
ALTER DEFAULT PRIVILEGES IN SCHEMA analytics
    GRANT SELECT ON TABLES TO analista_bi;
```

### Passo 5.2: Permitir Acesso Externo ao Usuário BI

Editar `pg_hba.conf` no **servidor réplica**:

```bash
sudo nano /etc/postgresql/16/main/pg_hba.conf
```

Adicionar regra para permitir conexão do Power BI:

```conf
# Acesso do Power BI/ferramentas analíticas à réplica
# TYPE  DATABASE            USER            ADDRESS                 METHOD
host    seu_banco_producao  analista_bi     <IP_POWER_BI>/32       scram-sha-256

# Para múltiplos IPs ou rede
host    seu_banco_producao  analista_bi     10.0.0.0/24            scram-sha-256

# Para acesso de qualquer lugar (menos seguro, apenas se necessário)
host    seu_banco_producao  analista_bi     0.0.0.0/0              scram-sha-256
```

Reiniciar PostgreSQL na réplica:

```bash
sudo systemctl reload postgresql  # Ou restart se reload não funcionar
```

### Passo 5.3: Testar Conexão do Usuário BI

```bash
# Da máquina do Power BI ou servidor analítico
psql -h <IP_SERVIDOR_REPLICA> -U analista_bi -d seu_banco_producao

# Testar query
SELECT current_database(), current_user, pg_is_in_recovery();
# pg_is_in_recovery() deve retornar 't' (true) na réplica
```

### Passo 5.4: String de Conexão para Power BI

Use esta string no Power BI:

```
Host: <IP_SERVIDOR_REPLICA>
Port: 5432
Database: seu_banco_producao
Username: analista_bi
Password: senha_forte_bi_2024
SSL Mode: prefer
```

---

## 6. Validação e Monitoramento

### Passo 6.1: Validar Replicação no Master

Conecte ao banco principal:

```sql
sudo -u postgres psql

-- Ver réplicas conectadas e status
SELECT
    client_addr AS ip_replica,
    usename AS usuario,
    application_name,
    state,
    sync_state,
    replay_lsn,
    pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn)::BIGINT / 1024 / 1024 AS lag_mb,
    pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn)::BIGINT AS lag_bytes
FROM pg_stat_replication;
```

**Resultado esperado:**

```
 ip_replica    | usuario    | application_name | state     | sync_state | lag_mb
---------------|------------|------------------|-----------|------------|--------
 192.168.1.50  | replicator | walreceiver      | streaming | async      |    0
```

**✅ Estado ideal:**

- `state`: **streaming** (replicando continuamente)
- `lag_mb`: **0 ou muito próximo de 0** (< 10 MB é aceitável)

### Passo 6.2: Validar Replicação na Réplica

```sql
sudo -u postgres psql

-- Confirmar que está em modo recovery
SELECT pg_is_in_recovery();
-- Deve retornar 't' (true)

-- Ver último WAL recebido e aplicado
SELECT
    pg_last_wal_receive_lsn() AS received,
    pg_last_wal_replay_lsn() AS replayed,
    pg_wal_lsn_diff(pg_last_wal_receive_lsn(), pg_last_wal_replay_lsn()) AS lag_bytes;

-- Informações de replicação
SELECT * FROM pg_stat_wal_receiver;
```

### Passo 6.3: Teste de Replicação Real

**No Master:**

```sql
-- Criar tabela de teste
CREATE TABLE teste_replicacao (
    id SERIAL PRIMARY KEY,
    timestamp TIMESTAMPTZ DEFAULT NOW(),
    mensagem TEXT
);

-- Inserir dados
INSERT INTO teste_replicacao (mensagem)
VALUES ('Teste 1'), ('Teste 2'), ('Teste 3');
```

**Na Réplica (aguarde 1-2 segundos):**

```sql
-- Verificar se os dados foram replicados
SELECT * FROM teste_replicacao;

-- Tentar fazer INSERT (deve falhar - read only)
INSERT INTO teste_replicacao (mensagem) VALUES ('Teste 4');
-- Erro esperado: ERROR:  cannot execute INSERT in a read-only transaction
```

### Passo 6.4: Monitoramento Contínuo

Criar script de monitoramento `/usr/local/bin/check_replication.sh`:

```bash
#!/bin/bash
# Script de monitoramento de replicação

echo "=========================================="
echo "Status de Replicação PostgreSQL 16.11"
echo "Data: $(date)"
echo "=========================================="

# No servidor MASTER
if [ "$1" = "master" ]; then
    sudo -u postgres psql -c "
        SELECT
            application_name,
            client_addr,
            state,
            pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn)::BIGINT / 1024 / 1024 AS lag_mb
        FROM pg_stat_replication;
    "
fi

# No servidor RÉPLICA
if [ "$1" = "replica" ]; then
    sudo -u postgres psql -c "
        SELECT
            pg_is_in_recovery() AS is_replica,
            pg_wal_lsn_diff(pg_last_wal_receive_lsn(), pg_last_wal_replay_lsn()) / 1024 / 1024 AS lag_mb;
    "
fi
```

Tornar executável:

```bash
sudo chmod +x /usr/local/bin/check_replication.sh

# Executar no master
/usr/local/bin/check_replication.sh master

# Executar na réplica
/usr/local/bin/check_replication.sh replica
```

### Passo 6.5: Alertas Recomendados

Configure monitoramento para alertar quando:

- Lag de replicação > 100 MB
- Conexão de replicação cair
- Disco da réplica > 85% de uso
- CPU da réplica > 80% por > 10 minutos

---

## 7. Troubleshooting

### Problema 1: Réplica não conecta ao Master

**Sintomas:**

```
FATAL:  could not connect to the primary server
```

**Soluções:**

```bash
# 1. Verificar conectividade
telnet <IP_MASTER> 5432

# 2. Verificar firewall no master
sudo ufw status
sudo firewall-cmd --list-all

# 3. Verificar pg_hba.conf permite conexão
sudo cat /etc/postgresql/16/main/pg_hba.conf | grep replicator

# 4. Testar autenticação manualmente
psql -h <IP_MASTER> -U replicator -d postgres -c "SELECT 1;"
```

### Problema 2: Lag de Replicação Alto

**Sintomas:** Lag > 100 MB ou crescendo continuamente

**Causas e Soluções:**

1. **Rede lenta:**

```bash
# Testar largura de banda
iperf3 -s  # No master
iperf3 -c <IP_MASTER>  # Na réplica
```

2. **Réplica com hardware insuficiente:**

```bash
# Verificar CPU/RAM
top
htop
```

3. **Queries pesadas na réplica:**

```sql
-- Identificar queries lentas
SELECT pid, query, state, query_start
FROM pg_stat_activity
WHERE state = 'active' AND query NOT LIKE '%pg_stat_activity%';

-- Cancelar query específica
SELECT pg_cancel_backend(pid);
```

### Problema 3: Espaço em Disco Cheio no Master

**Sintomas:**

```
PANIC: could not write to file "pg_wal/...": No space left on device
```

**Soluções:**

```bash
# Verificar espaço
df -h /var/lib/postgresql/

# Verificar tamanho de WAL
du -sh /var/lib/postgresql/16/main/pg_wal/

# Limpar WALs antigos manualmente (cuidado!)
sudo -u postgres pg_archivecleanup /var/lib/postgresql/16/main/pg_wal 000000010000000000000010
```

### Problema 4: Réplica Dessincronizada

**Reinicializar réplica completamente:**

```bash
# Na réplica
sudo systemctl stop postgresql
sudo rm -rf /var/lib/postgresql/16/main/*

# Refazer basebackup (Passo 4.3)
sudo -u postgres pg_basebackup -h <IP_MASTER> -D /var/lib/postgresql/16/main -U replicator -P -v -R -X stream -C -S replica_slot_1

sudo systemctl start postgresql
```

---

## 8. Manutenção e Boas Práticas

### Rotina Diária

- [ ] Verificar lag de replicação: `< 10 MB`
- [ ] Verificar status da conexão: `streaming`
- [ ] Verificar logs de erro em ambos servidores

### Rotina Semanal

- [ ] Analisar queries lentas na réplica
- [ ] Verificar espaço em disco (ambos)
- [ ] Revisar configuração de pg_hba.conf
- [ ] Testar backup do master

### Rotina Mensal

- [ ] Testar failover manual (em ambiente de testes)
- [ ] Revisar performance da replicação
- [ ] Atualizar documentação de configurações
- [ ] Verificar e limpar slots de replicação órfãos

### Boas Práticas

1. **Sempre use slots de replicação** - Evita que WALs sejam removidos antes da réplica aplicar
2. **Monitore o lag constantemente** - Configure alertas
3. **Nunca escreva na réplica** - É read-only por design
4. **Mantenha versões iguais** - Master e réplica devem ter mesma versão
5. **Backups independentes** - Réplica NÃO substitui backup
6. **Teste failover regularmente** - Saiba como promover réplica a master
7. **Documentação atualizada** - Mantenha IPs, senhas e configurações documentadas

### Comandos Úteis de Referência

```bash
# Ver configuração ativa
sudo -u postgres psql -c "SHOW config_file;"

# Recarregar configuração sem restart
sudo systemctl reload postgresql

# Ver conexões ativas
sudo -u postgres psql -c "SELECT * FROM pg_stat_activity;"

# Ver tamanho dos bancos
sudo -u postgres psql -c "\l+"

# Ver uso de espaço por tabela
sudo -u postgres psql -d seu_banco -c "\dt+ public.*"
```

---

## Resumo do Processo

```
┌─────────────────────────────────────────────────────────┐
│                   IMPLEMENTAÇÃO                         │
├─────────────────────────────────────────────────────────┤
│                                                         │
│  1. ☑ Decisão: Servidor Separado                       │
│  2. ☑ Preparar Master (usuário, pg_hba, postgresql)    │
│  3. ☑ Reiniciar Master                                  │
│  4. ☑ Preparar Réplica (limpar dados, basebackup)      │
│  5. ☑ Iniciar Réplica                                   │
│  6. ☑ Criar usuário de leitura (analista_bi)           │
│  7. ☑ Validar replicação (lag, streaming)              │
│  8. ☑ Testar conexão do Power BI                        │
│  9. ☑ Configurar monitoramento                          │
│ 10. ☑ Documentar configurações                          │
│                                                         │
└─────────────────────────────────────────────────────────┘
```

---

## Checklist Final de Validação

Antes de considerar a implementação completa, valide:

- [ ] Replicação em estado `streaming`
- [ ] Lag de replicação < 10 MB
- [ ] Teste de inserção no master aparece na réplica
- [ ] Usuário `analista_bi` consegue ler da réplica
- [ ] Usuário `analista_bi` NÃO consegue escrever na réplica
- [ ] Power BI conecta com sucesso na réplica
- [ ] Monitoramento configurado e funcionando
- [ ] Documentação de IPs e senhas em local seguro
- [ ] Equipe treinada no processo

---

## Contato e Suporte

Para dúvidas sobre esta implementação, consulte:

- Documentação oficial: https://www.postgresql.org/docs/16/warm-standby.html
- Time de infraestrutura/DBA da empresa
- Esta POC: /home/hyperx/Poc/voz-postgre-replica

**Data da última atualização:** Janeiro 2026
**Responsável:** [Seu Nome/Equipe]
