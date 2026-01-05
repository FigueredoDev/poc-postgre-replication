FROM postgres:16.11

LABEL description="PostgreSQL 16.11 Replica (Hot Standby) for Streaming Replication POC"

# Copy setup script
COPY setup-replica.sh /setup-replica.sh

# Make script executable
RUN chmod +x /setup-replica.sh

# Override entrypoint to run our custom setup
ENTRYPOINT ["/setup-replica.sh"]

