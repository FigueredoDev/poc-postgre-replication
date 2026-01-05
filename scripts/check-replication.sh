#!/bin/bash
# =============================================================================
# Script de Verificação de Replicação PostgreSQL
# =============================================================================

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "==================================================================="
echo "Verificação de Replicação PostgreSQL"
echo "==================================================================="
echo ""

# Check if containers are running
echo -e "${YELLOW}1. Verificando containers...${NC}"
if docker ps --format '{{.Names}}' | grep -q "pg_master"; then
    echo -e "   ${GREEN}✓${NC} pg_master está rodando"
else
    echo -e "   ${RED}✗${NC} pg_master NÃO está rodando"
    exit 1
fi

if docker ps --format '{{.Names}}' | grep -q "pg_replica"; then
    echo -e "   ${GREEN}✓${NC} pg_replica está rodando"
else
    echo -e "   ${RED}✗${NC} pg_replica NÃO está rodando"
    exit 1
fi
echo ""

# Check Master status
echo -e "${YELLOW}2. Verificando Master...${NC}"
MASTER_STATUS=$(docker exec pg_master psql -U postgres -d app_database -t -c "SELECT 'OK';" 2>/dev/null | tr -d ' ')
if [ "$MASTER_STATUS" = "OK" ]; then
    echo -e "   ${GREEN}✓${NC} Master está acessível"
else
    echo -e "   ${RED}✗${NC} Master NÃO está acessível"
    exit 1
fi
echo ""

# Check Replica status
echo -e "${YELLOW}3. Verificando Réplica...${NC}"
REPLICA_STATUS=$(docker exec pg_replica psql -U postgres -d app_database -t -c "SELECT 'OK';" 2>/dev/null | tr -d ' ')
if [ "$REPLICA_STATUS" = "OK" ]; then
    echo -e "   ${GREEN}✓${NC} Réplica está acessível"
else
    echo -e "   ${RED}✗${NC} Réplica NÃO está acessível"
    exit 1
fi

# Check if replica is in recovery mode
IN_RECOVERY=$(docker exec pg_replica psql -U postgres -d app_database -t -c "SELECT pg_is_in_recovery();" 2>/dev/null | tr -d ' ')
if [ "$IN_RECOVERY" = "t" ]; then
    echo -e "   ${GREEN}✓${NC} Réplica está em modo recovery (Hot Standby)"
else
    echo -e "   ${RED}✗${NC} Réplica NÃO está em modo recovery"
fi
echo ""

# Check replication status
echo -e "${YELLOW}4. Verificando status da replicação...${NC}"
REPLICATION_STATE=$(docker exec pg_master psql -U postgres -d app_database -t -c "SELECT state FROM pg_stat_replication LIMIT 1;" 2>/dev/null | tr -d ' ')
if [ "$REPLICATION_STATE" = "streaming" ]; then
    echo -e "   ${GREEN}✓${NC} Replicação está ativa (streaming)"
else
    echo -e "   ${RED}✗${NC} Estado da replicação: $REPLICATION_STATE"
fi

# Get replication lag
LAG=$(docker exec pg_master psql -U postgres -d app_database -t -c "SELECT ROUND((pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))::numeric / 1024 / 1024, 2) FROM pg_stat_replication LIMIT 1;" 2>/dev/null | tr -d ' ')
if [ -n "$LAG" ]; then
    echo -e "   ${GREEN}✓${NC} Lag de replicação: ${LAG} MB"
fi
echo ""

# Test data replication
echo -e "${YELLOW}5. Testando replicação de dados...${NC}"
TEST_VALUE="test_$(date +%s)"
docker exec pg_master psql -U postgres -d app_database -c "INSERT INTO test_replication (message) VALUES ('$TEST_VALUE');" > /dev/null 2>&1
sleep 2
REPLICA_VALUE=$(docker exec pg_replica psql -U postgres -d app_database -t -c "SELECT message FROM test_replication WHERE message = '$TEST_VALUE';" 2>/dev/null | tr -d ' ')
if [ "$REPLICA_VALUE" = "$TEST_VALUE" ]; then
    echo -e "   ${GREEN}✓${NC} Dados replicados com sucesso"
else
    echo -e "   ${RED}✗${NC} Dados NÃO foram replicados"
fi
echo ""

# Test read-only on replica
echo -e "${YELLOW}6. Verificando proteção de escrita na Réplica...${NC}"
WRITE_ERROR=$(docker exec pg_replica psql -U postgres -d app_database -c "INSERT INTO test_replication (message) VALUES ('should_fail');" 2>&1 || true)
if echo "$WRITE_ERROR" | grep -q "read-only"; then
    echo -e "   ${GREEN}✓${NC} Réplica está corretamente em modo Read-Only"
else
    echo -e "   ${RED}✗${NC} Réplica NÃO está em modo Read-Only (PROBLEMA!)"
fi
echo ""

echo "==================================================================="
echo -e "${GREEN}Verificação completa!${NC}"
echo "==================================================================="

