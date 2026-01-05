FROM postgres:16.11

LABEL description="PostgreSQL 16.11 Master for Streaming Replication POC"

# Copy configuration files
COPY postgresql.conf /etc/postgresql/postgresql.conf
COPY pg_hba.conf /etc/postgresql/pg_hba.conf
COPY init-master.sh /docker-entrypoint-initdb.d/init-master.sh

# Make init script executable
RUN chmod +x /docker-entrypoint-initdb.d/init-master.sh

# Use custom configuration
CMD ["postgres", "-c", "config_file=/etc/postgresql/postgresql.conf", "-c", "hba_file=/etc/postgresql/pg_hba.conf"]

