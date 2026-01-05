# POC - PostgreSQL 16.11 Streaming Replication

Prova de Conceito para validar a arquitetura de replicação PostgreSQL visando segregar cargas OLTP (aplicação) e OLAP (Power BI/relatórios).

## Quick Start

```bash
# Iniciar os containers
make up

# Verificar status da replicação
make status

# Executar suite de testes
make test-full

# Ver todos os comandos disponíveis
make help
```

## Arquitetura

```
┌─────────────────┐       WAL Stream       ┌─────────────────┐
│   pg_master     │ ─────────────────────► │   pg_replica    │
│  (R/W - 5432)   │        async           │  (R/O - 5433)   │
└─────────────────┘                        └─────────────────┘
        │                                          │
   Aplicação                                   Power BI
```

## Comandos Principais

| Comando              | Descrição                          |
| -------------------- | ---------------------------------- |
| `make up`            | Inicia os containers               |
| `make down`          | Para os containers                 |
| `make status`        | Status da replicação               |
| `make test-full`     | Executa todos os testes            |
| `make shell-master`  | Acesso psql ao Master              |
| `make shell-replica` | Acesso psql à Réplica              |
| `make clean`         | Remove tudo (containers + volumes) |
| `make rebuild`       | Reconstrói do zero                 |

## Conexão

| Servidor | Host      | Porta | Usuário  | Senha    | Uso             |
| -------- | --------- | ----- | -------- | -------- | --------------- |
| Master   | localhost | 5432  | postgres | postgres | Aplicação (R/W) |
| Réplica  | localhost | 5433  | postgres | postgres | Power BI (R/O)  |

## Documentação

- [Guia Completo de Setup](docs/poc-setup-guide.md)
- [Contexto do Problema](problem-doc.md)

## Requisitos

- Docker 20.10+
- Docker Compose 2.0+
- Make
