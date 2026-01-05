#!/bin/bash
set -e

echo "=== PostgreSQL Replica Setup Script ==="
echo "Master Host: $MASTER_HOST"
echo "Master Port: $MASTER_PORT"

# Data directory
PGDATA="/var/lib/postgresql/data"

# Function to wait for master to be ready
wait_for_master() {
    echo "Waiting for master to be ready..."
    until PGPASSWORD=$REPLICATION_PASSWORD pg_isready -h $MASTER_HOST -p $MASTER_PORT -U $REPLICATION_USER; do
        echo "Master is not ready yet. Retrying in 2 seconds..."
        sleep 2
    done
    echo "Master is ready!"
}

# Function to check if data directory is initialized
is_initialized() {
    if [ -f "$PGDATA/PG_VERSION" ]; then
        return 0
    else
        return 1
    fi
}

# Function to check if this is a standby
is_standby() {
    if [ -f "$PGDATA/standby.signal" ]; then
        return 0
    else
        return 1
    fi
}

# Main setup logic
if is_initialized && is_standby; then
    echo "Replica is already initialized. Starting PostgreSQL..."
else
    echo "Initializing replica from master..."
    
    # Wait for master to be available
    wait_for_master
    
    # Small additional delay to ensure master is fully ready
    sleep 5
    
    # Clear data directory if it exists
    rm -rf ${PGDATA}/*
    
    # Perform base backup from master
    echo "Running pg_basebackup..."
    PGPASSWORD=$REPLICATION_PASSWORD pg_basebackup \
        -h $MASTER_HOST \
        -p $MASTER_PORT \
        -U $REPLICATION_USER \
        -D $PGDATA \
        -Fp \
        -Xs \
        -P \
        -R \
        -v
    
    echo "Base backup completed!"
    
    # Ensure standby.signal exists (should be created by -R flag)
    if [ ! -f "$PGDATA/standby.signal" ]; then
        touch $PGDATA/standby.signal
        echo "Created standby.signal"
    fi
    
    # Verify postgresql.auto.conf has primary_conninfo
    if grep -q "primary_conninfo" "$PGDATA/postgresql.auto.conf"; then
        echo "primary_conninfo is configured"
    else
        # Add primary_conninfo manually if not present
        echo "primary_conninfo = 'host=$MASTER_HOST port=$MASTER_PORT user=$REPLICATION_USER password=$REPLICATION_PASSWORD'" >> $PGDATA/postgresql.auto.conf
        echo "Added primary_conninfo to postgresql.auto.conf"
    fi
    
    # Add hot_standby setting
    echo "hot_standby = on" >> $PGDATA/postgresql.auto.conf
    
    # Set correct permissions
    chown -R postgres:postgres $PGDATA
    chmod 700 $PGDATA
    
    echo "Replica setup completed!"
fi

# Start PostgreSQL as the postgres user
echo "Starting PostgreSQL replica..."
exec gosu postgres postgres

