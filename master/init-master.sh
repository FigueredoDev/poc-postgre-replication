#!/bin/bash
set -e

# Create replication user
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Create replication user with replication privileges
    CREATE ROLE $REPLICATION_USER WITH REPLICATION LOGIN ENCRYPTED PASSWORD '$REPLICATION_PASSWORD';
    
    -- Create a test table for POC validation
    CREATE TABLE IF NOT EXISTS test_replication (
        id SERIAL PRIMARY KEY,
        message VARCHAR(255) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
    );
    
    -- Insert initial test data
    INSERT INTO test_replication (message) VALUES ('Initial data from master');
    
    -- Grant read permissions to replication user (optional)
    GRANT SELECT ON ALL TABLES IN SCHEMA public TO $REPLICATION_USER;
EOSQL

echo "Master initialization completed successfully!"
echo "Replication user '$REPLICATION_USER' created."
echo "Test table 'test_replication' created with initial data."

