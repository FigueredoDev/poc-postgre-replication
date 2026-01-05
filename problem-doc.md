# Documentação Técnica: Arquitetura de Leitura Dedicada para Power BI

**Projeto:** Segregação de Carga Analítica (OLAP) e Transacional (OLTP)
**Tecnologia:** PostgreSQL 16.11 (Streaming Replication)
**Ambiente:** On-Premise

## 1\. Contexto e Objetivo

Atualmente, o Power BI consome dados de um backup do dia anterior (D-1) para evitar sobrecarga no banco de produção. Isso resulta em dados desatualizados para a tomada de decisão.

**O objetivo desta implementação é:**

1.  Fornecer dados em **quase tempo real** (Real-Time) para o time de BI.
2.  Garantir **zero impacto de performance** no banco da aplicação principal durante cargas pesadas de relatórios.
3.  Utilizar recursos nativos do PostgreSQL 16.11 sem custos de licenciamento de software adicional.

## 2\. Visão Geral da Arquitetura

A solução utiliza o mecanismo de **Streaming Replication** assíncrono.

- **Nó Principal (Master/Primary):** Aceita Leitura e Escrita (R/W). Envia os logs de transação (WAL - Write-Ahead Logging) para a réplica.
- **Nó Réplica (Standby):** Somente Leitura (Read-Only). Recebe os WALs e aplica as mudanças. Configurado como `Hot Standby` para aceitar conexões do Power BI.

## 3\. Pré-requisitos

- Dois servidores (ou VMs) com conectividade de rede na porta `5432`.
- PostgreSQL 16.11 instalado em ambos (mesma versão menor recomendada, ex: 16.11).
- Espaço em disco na Réplica igual ou superior ao do Principal.

---

## 4\. Implementação Passo-a-Passo

### Passo A: Configuração no Nó Principal (Master)

**1. Criar utilizador de replicação**
Este utilizador será usado apenas para o transporte de dados entre os servidores. Execute no banco:

```sql
CREATE ROLE replicator WITH REPLICATION LOGIN ENCRYPTED PASSWORD 'SuaSenhaForteDeReplicacao';
```

**2. Configurar `postgresql.conf`**
Localize o arquivo de configuração e ajuste os parâmetros para permitir o envio de WALs.

```ini
# Define o nível de informação no log para suportar réplicas
wal_level = replica

# Número máximo de conexões de réplicas simultâneas
max_wal_senders = 5

# (Opcional) Define quanto tempo manter logs antigos se a réplica cair,
# evitando que ela precise ser recriada do zero rapidamente.
wal_keep_size = 512MB
```

**3. Configurar autenticação (`pg_hba.conf`)**
Permitir que o servidor da Réplica se conecte. Adicione esta linha no final do arquivo:

```text
# TYPE  DATABASE     USER           ADDRESS              METHOD
host    replication  replicator     <IP_DA_REPLICA>/32   md5
```

_\> Nota: Substitua `<IP_DA_REPLICA>` pelo IP real do servidor secundário._

**4. Aplicar alterações**
Reinicie o serviço do PostgreSQL no Principal para carregar as configurações.

---

### Passo B: Configuração no Nó Réplica (Standby)

**1. Preparar o diretório de dados**
O diretório de dados (`/var/lib/postgresql/16/main` ou similar) deve estar vazio. Se já houver um banco iniciado, pare o serviço e limpe o diretório (faça backup antes se necessário).

```bash
sudo systemctl stop postgresql
# Cuidado: este comando apaga os dados existentes na pasta
rm -rf /var/lib/postgresql/16/main/*
```

**2. Clonagem Inicial (Base Backup)**
Execute este comando no terminal do servidor da Réplica para copiar os dados do Principal.

```bash
# Substitua <IP_DO_MASTER> pelo IP do banco de produção
sudo -u postgres pg_basebackup -h <IP_DO_MASTER> -D /var/lib/postgresql/16/main -U replicator -P -v -R -X stream
```

- `-R`: Cria automaticamente o arquivo de configuração de conexão.
- `-X stream`: Garante que os logs gerados durante o backup sejam incluídos.

**3. Configurar `postgresql.conf` da Réplica**
Garanta que estas configurações estão ativas para permitir consultas de leitura:

```ini
# Permite consultas de leitura enquanto o banco está recuperando/replicando
hot_standby = on
```

**4. Verificar configuração de conexão**
Como usamos a flag `-R` no passo 2, o PostgreSQL 16.11 deve ter adicionado as configurações de conexão no arquivo `postgresql.auto.conf` ou no `postgresql.conf`. Verifique se existe a linha:

```ini
primary_conninfo = 'user=replicator password=SuaSenhaForteDeReplicacao host=<IP_DO_MASTER> port=5432 sslmode=prefer'
```

**5. Ativar modo Standby**
Crie um arquivo vazio chamado `standby.signal` no diretório de dados. Isso diz ao Postgres 16.11: "Tu és uma réplica".

```bash
sudo -u postgres touch /var/lib/postgresql/16/main/standby.signal
```

**6. Iniciar a Réplica**

```bash
sudo systemctl start postgresql
```

---

## 5\. Validação e Monitoramento

Para garantir que a replicação está a funcionar, execute esta consulta no **Banco Principal**:

```sql
SELECT
    client_addr AS ip_replica,
    usename AS usuario,
    state,
    sync_state,
    (pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))::float / 1024 / 1024 as lag_mb
FROM pg_stat_replication;
```

- Se retornar uma linha com `state = streaming`, a replicação está ativa.
- `lag_mb` mostra o atraso em Megabytes. Deve ser próximo de 0.
