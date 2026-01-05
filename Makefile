# =============================================================================
# POC PostgreSQL 16.11 Streaming Replication - Makefile
# =============================================================================

.PHONY: help up down logs status test-insert test-read test-write-replica \
        shell-master shell-replica clean rebuild build

# Default target
help:
	@echo "==================================================================="
	@echo "POC PostgreSQL 16.11 Streaming Replication - Comandos Disponíveis"
	@echo "==================================================================="
	@echo ""
	@echo "  make up                 - Inicia todos os containers"
	@echo "  make down               - Para e remove os containers"
	@echo "  make logs               - Mostra logs de todos os containers"
	@echo "  make logs-master        - Mostra logs do Master"
	@echo "  make logs-replica       - Mostra logs da Réplica"
	@echo "  make status             - Verifica status da replicação"
	@echo "  make test-insert        - Insere dados de teste no Master"
	@echo "  make test-read          - Lê dados de teste da Réplica"
	@echo "  make test-write-replica - Testa bloqueio de escrita na Réplica"
	@echo "  make test-full          - Executa todos os testes"
	@echo "  make shell-master       - Abre shell psql no Master"
	@echo "  make shell-replica      - Abre shell psql na Réplica"
	@echo "  make clean              - Remove containers e volumes"
	@echo "  make rebuild            - Reconstrói tudo do zero"
	@echo "  make build              - Apenas builda as imagens"
	@echo ""

# =============================================================================
# Container Management
# =============================================================================

build:
	@echo "Building Docker images..."
	docker compose build

up:
	@echo "Starting containers..."
	docker compose up -d
	@echo ""
	@echo "Aguardando containers inicializarem..."
	@sleep 10
	@echo ""
	@echo "Containers iniciados! Aguarde mais alguns segundos para a réplica sincronizar."
	@echo "Use 'make status' para verificar o status da replicação."
	@echo "Use 'make logs' para acompanhar os logs."

down:
	@echo "Stopping containers..."
	docker compose down

logs:
	docker compose logs -f

logs-master:
	docker compose logs -f pg_master

logs-replica:
	docker compose logs -f pg_replica

# =============================================================================
# Replication Status
# =============================================================================

status:
	@echo "==================================================================="
	@echo "Status da Replicação PostgreSQL"
	@echo "==================================================================="
	@echo ""
	@echo "--- Verificando no Master (pg_stat_replication) ---"
	@docker exec pg_master psql -U postgres -d app_database -c "\
		SELECT \
			client_addr AS ip_replica, \
			usename AS usuario, \
			state, \
			sync_state, \
			sent_lsn, \
			replay_lsn, \
			(pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))::float / 1024 / 1024 as lag_mb \
		FROM pg_stat_replication;" || echo "Erro: Master não está acessível ou não há réplicas conectadas."
	@echo ""
	@echo "--- Verificando modo da Réplica ---"
	@docker exec pg_replica psql -U postgres -d app_database -c "SELECT pg_is_in_recovery();" || echo "Erro: Réplica não está acessível."

# =============================================================================
# Tests
# =============================================================================

test-insert:
	@echo "==================================================================="
	@echo "Inserindo dados de teste no Master..."
	@echo "==================================================================="
	@docker exec pg_master psql -U postgres -d app_database -c "\
		INSERT INTO test_replication (message) \
		VALUES ('Test message at $(shell date +%Y-%m-%d\ %H:%M:%S)') \
		RETURNING *;"
	@echo ""
	@echo "Dados inseridos com sucesso no Master!"

test-read:
	@echo "==================================================================="
	@echo "Lendo dados da Réplica..."
	@echo "==================================================================="
	@docker exec pg_replica psql -U postgres -d app_database -c "\
		SELECT * FROM test_replication ORDER BY created_at DESC LIMIT 10;"
	@echo ""
	@echo "Se os dados aparecem aqui, a replicação está funcionando!"

test-write-replica:
	@echo "==================================================================="
	@echo "Testando escrita na Réplica (deve FALHAR)..."
	@echo "==================================================================="
	@docker exec pg_replica psql -U postgres -d app_database -c "\
		INSERT INTO test_replication (message) VALUES ('This should fail');" 2>&1 || true
	@echo ""
	@echo "Se você viu um erro 'cannot execute INSERT in a read-only transaction',"
	@echo "significa que a Réplica está corretamente configurada como Read-Only!"

test-full:
	@echo "==================================================================="
	@echo "Executando suite completa de testes..."
	@echo "==================================================================="
	@echo ""
	@$(MAKE) status
	@echo ""
	@echo "-------------------------------------------------------------------"
	@echo ""
	@$(MAKE) test-insert
	@echo ""
	@sleep 2
	@echo "-------------------------------------------------------------------"
	@echo ""
	@$(MAKE) test-read
	@echo ""
	@echo "-------------------------------------------------------------------"
	@echo ""
	@$(MAKE) test-write-replica
	@echo ""
	@echo "==================================================================="
	@echo "Suite de testes finalizada!"
	@echo "==================================================================="

# =============================================================================
# Shell Access
# =============================================================================

shell-master:
	@echo "Conectando ao Master (pg_master)..."
	@docker exec -it pg_master psql -U postgres -d app_database

shell-replica:
	@echo "Conectando à Réplica (pg_replica)..."
	@docker exec -it pg_replica psql -U postgres -d app_database

# =============================================================================
# Cleanup
# =============================================================================

clean:
	@echo "Removendo containers e volumes..."
	docker compose down -v --remove-orphans
	@echo "Limpeza concluída!"

rebuild: clean build up
	@echo ""
	@echo "Rebuild completo! Aguarde alguns segundos para a replicação iniciar."
	@echo "Use 'make status' para verificar."

