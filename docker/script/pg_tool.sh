#!/bin/bash

set -e

# ----- Colors -----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# ----- Logging Functions -----
log_info()    { echo -e "${BLUE}ℹ️  $(date '+%Y-%m-%d %H:%M:%S') - $1${NC}"; }
log_success() { echo -e "${GREEN}✅ $(date '+%Y-%m-%d %H:%M:%S') - $1${NC}"; }
log_error()   { echo -e "${RED}❌ $(date '+%Y-%m-%d %H:%M:%S') - $1${NC}"; }
log_warning() { echo -e "${YELLOW}⚠️  $(date '+%Y-%m-%d %H:%M:%S') - $1${NC}"; }

# ----- Default Values -----
RETENTION_DAYS=7
SKIP_CONFIRM=false
CLEAN_DB=false
BACKUP_DIR="backups"
DB_HOST="localhost"
DB_PORT="5432"
SCHEMA="public"
ADMIN_DB="postgres"
TEMP_DIR="/tmp"

# ----- Main Help -----
print_help() {
    echo -e "${BLUE}PostgreSQL Backup & Restore Tool${NC}"
    echo ""
    echo "Usage:"
    echo "  ./pg_tool.sh backup [options]"
    echo "  ./pg_tool.sh restore <backup_file> [options]"
    echo ""
    echo "Commands:"
    echo "  backup     Create a backup of PostgreSQL database"
    echo "  restore    Restore a PostgreSQL database from backup"
    echo ""
    echo "Common Options:"
    echo "  -c, --container <name>    PostgreSQL container name"
    echo "  -n, --db-name <name>      Database name"
    echo "  -u, --db-user <user>      Database username"
    echo "  -p, --db-pass <pass>      Database password"
    echo "  --host <host>             Database host (default: localhost)"
    echo "  --port <port>             Database port (default: 5432)"
    echo "  --admin-db <name>         Admin database (default: postgres)"
    echo "  --schema <name>           Target schema (default: public)"
    echo "  --temp-dir <path>         Temp directory (default: /tmp)"
    echo "  --backup-dir <path>       Backup directory (default: backups)"
    echo "  -h, --help                Show this help message"
    echo ""
    echo "Run './pg_tool.sh <command> -h' for command-specific options."
}

# ----- Backup Help -----
print_backup_help() {
    echo -e "${BLUE}PostgreSQL Backup Command${NC}"
    echo ""
    echo "Usage: ./pg_tool.sh backup [options]"
    echo ""
    echo "Required Options:"
    echo "  -c, --container <name>    PostgreSQL container name"
    echo "  -n, --db-name <name>      Database name"
    echo "  -u, --db-user <user>      Database username"
    echo "  -p, --db-pass <pass>      Database password"
    echo ""
    echo "Backup Options:"
    echo "  -r, --retention <days>    Retention days for backup files (default: 7)"
    echo "  -f, --file-name <name>    Custom backup file name prefix"
    echo "  --backup-dir <path>       Backup directory (default: backups)"
    echo ""
    echo "Database Connection Options:"
    echo "  --host <host>             Database host (default: localhost)"
    echo "  --port <port>             Database port (default: 5432)"
    echo "  --admin-db <name>         Admin database (default: postgres)"
    echo "  --schema <name>           Schema to backup (default: public)"
    echo ""
    echo "Other Options:"
    echo "  --temp-dir <path>         Temp directory (default: /tmp)"
    echo "  -h, --help                Show this help message"
    echo ""
    echo "Examples:"
    echo "  ./pg_tool.sh backup -c pg-container -n mydb -u user -p pass"
    echo "  ./pg_tool.sh backup -c pg-container -n mydb -u user -p pass -r 14 -f mybackup"
}

# ----- Restore Help -----
print_restore_help() {
    echo -e "${BLUE}PostgreSQL Restore Command${NC}"
    echo ""
    echo "Usage: ./pg_tool.sh restore <backup_file> [options]"
    echo ""
    echo "Required Arguments:"
    echo "  <backup_file>             Path to the backup file to restore"
    echo ""
    echo "Required Options:"
    echo "  -c, --container <name>    PostgreSQL container name"
    echo "  -n, --db-name <name>      Database name"
    echo "  -u, --db-user <user>      Database username"
    echo "  -p, --db-pass <pass>      Database password"
    echo ""
    echo "Restore Options:"
    echo "  -s, --stop-container <name> Temporarily stop another container during restore"
    echo "  -y, --yes                   Skip confirmation prompt"
    echo "  -d, --drop                  Drop and recreate DB before restore"
    echo ""
    echo "Database Connection Options:"
    echo "  --host <host>             Database host (default: localhost)"
    echo "  --port <port>             Database port (default: 5432)"
    echo "  --admin-db <name>         Admin database (default: postgres)"
    echo "  --schema <name>           Target schema (default: public)"
    echo ""
    echo "Other Options:"
    echo "  --temp-dir <path>         Temp directory (default: /tmp)"
    echo "  -h, --help                Show this help message"
    echo ""
    echo "Examples:"
    echo "  ./pg_tool.sh restore backup.dump -c pg-container -n mydb -u user -p pass"
    echo "  ./pg_tool.sh restore backup.dump -c pg-container -n mydb -u user -p pass -d -y"
}
# ----- Common Functions -----
check_container() {
    if ! docker ps --format "{{.Names}}" | grep -q "^$CONTAINER_NAME$"; then
        log_error "Container $CONTAINER_NAME is not running!"
        docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
        exit 1
    fi
    log_info "Container $CONTAINER_NAME is running ✓"
}

check_database_connection() {
    log_info "Checking database connection..."
    if docker exec "$CONTAINER_NAME" \
        env PGPASSWORD="$DB_PASS" \
        pg_isready -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" >/dev/null 2>&1; then
        log_success "Database connection successful ✓"
    else
        log_error "Cannot connect to database!"
        docker logs --tail=20 "$CONTAINER_NAME"
        exit 1
    fi
}

create_backup_dir() {
    # Nếu chưa tồn tại thì tạo
    if [[ ! -d "$BACKUP_DIR" ]]; then
        log_info "Creating backup directory: $BACKUP_DIR"
        mkdir -p "$BACKUP_DIR" || {
            log_error "Failed to create backup directory: $BACKUP_DIR"
            exit 1
        }
    fi

    # Convert to absolute path
    BACKUP_DIR=$(realpath "$BACKUP_DIR")

    # Check write permissions
    if [[ ! -w "$BACKUP_DIR" ]]; then
        log_error "No write permission to backup directory: $BACKUP_DIR"
        exit 1
    fi

    log_info "Using backup directory: $BACKUP_DIR"
}


# ----- Backup Functions -----
create_dump_backup() {
    local TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    local DUMP_FILE="$BACKUP_DIR/${BACKUP_NAME:-$DB_NAME}-backup-$TIMESTAMP.dump"
    local TEMP_DUMP="$TEMP_DIR/backup_$TIMESTAMP.dump"

    log_info "Creating DUMP format backup (binary)..."
    if docker exec "$CONTAINER_NAME" \
        env PGPASSWORD="$DB_PASS" \
        pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
        -Fc --no-owner --no-privileges -f "$TEMP_DUMP"; then
        docker cp "$CONTAINER_NAME:$TEMP_DUMP" "$DUMP_FILE"
        log_success "DUMP backup completed: $(basename "$DUMP_FILE")"
        local size=$(stat -c%s "$DUMP_FILE" 2>/dev/null)
        log_info "File size: $(numfmt --to=iec $size)"
        return 0
    else
        log_error "Failed to create DUMP backup!"
        return 1
    fi
}

create_sql_backup() {
    local TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    local SQL_FILE="$BACKUP_DIR/${BACKUP_NAME:-$DB_NAME}-backup-$TIMESTAMP.sql"
    local TEMP_SQL="$TEMP_DIR/backup_$TIMESTAMP.sql"

    log_info "Creating SQL format backup (text)..."
    if docker exec "$CONTAINER_NAME" \
        env PGPASSWORD="$DB_PASS" \
        pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
        --no-owner --no-privileges --create --clean -f "$TEMP_SQL"; then
        docker cp "$CONTAINER_NAME:$TEMP_SQL" "$SQL_FILE"
        gzip "$SQL_FILE"
        log_success "SQL backup completed: $(basename "$SQL_FILE.gz")"
        local size=$(stat -c%s "$SQL_FILE.gz" 2>/dev/null)
        log_info "Compressed file size: $(numfmt --to=iec $size)"
        return 0
    else
        log_error "Failed to create SQL backup!"
        return 1
    fi
}

create_backup_info() {
    local TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    local INFO_FILE="$BACKUP_DIR/${BACKUP_NAME:-$DB_NAME}-backup-$TIMESTAMP.info"

    cat > "$INFO_FILE" << EOF
# BACKUP INFORMATION
# Generated: $(date '+%Y-%m-%d %H:%M:%S')
# ==========================================

BACKUP_DATE=$(date '+%Y-%m-%d %H:%M:%S')
BACKUP_TIMESTAMP=$TIMESTAMP
CONTAINER_NAME=$CONTAINER_NAME
DATABASE_NAME=$DB_NAME
DATABASE_USER=$DB_USER
DATABASE_HOST=$DB_HOST
DATABASE_PORT=$DB_PORT
SCHEMA=$SCHEMA
POSTGRESQL_VERSION=$(docker exec "$CONTAINER_NAME" psql --version | head -n1)

# Container Info
CONTAINER_ID=$(docker ps -q --filter name="$CONTAINER_NAME")
CONTAINER_IMAGE=$(docker inspect --format='{{.Config.Image}}' "$CONTAINER_NAME")
CONTAINER_CREATED=$(docker inspect --format='{{.Created}}' "$CONTAINER_NAME")

# Database Stats
$(docker exec "$CONTAINER_NAME" env PGPASSWORD="$DB_PASS" psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" -c "\l+" | grep "$DB_NAME")

# Restore Commands:
# =================
# DUMP format: pg_restore -h $DB_HOST -p $DB_PORT -U $DB_USER -d $DB_NAME -v $DUMP_FILE
# SQL format:  gunzip -c $SQL_FILE.gz | psql -h $DB_HOST -p $DB_PORT -U $DB_USER -d $ADMIN_DB
EOF
    log_info "Created info file: $(basename "$INFO_FILE")"
}

cleanup_old_backups() {
    log_info "Cleaning up old backups (keeping $RETENTION_DAYS days)..."
    local deleted_count=0
    while IFS= read -r -d '' file; do
        rm "$file"
        ((deleted_count++))
        log_info "Deleted: $(basename "$file")"
    done < <(find "$BACKUP_DIR" -type f \( -name "*.dump" -o -name "*.sql.gz" -o -name "*.info" \) -mtime +$RETENTION_DAYS -print0 2>/dev/null)
    [[ $deleted_count -eq 0 ]] && log_info "No old backups to delete" || log_success "Deleted $deleted_count old backup files"
}

# ----- Restore Functions -----
do_restore() {
    local BACKUP_FILE="$1"
    local TEMP_RESTORE="$TEMP_DIR/restore_$(date +%s).dump"

    # Validate backup file
    if [[ ! -f "$BACKUP_FILE" ]]; then
        log_error "Backup file not found: $BACKUP_FILE"
        exit 1
    fi

    # Confirm restore
    if [[ "$SKIP_CONFIRM" = false ]]; then
        echo ""
        log_warning "RESTORE DATABASE"
        echo "=================="
        echo "Container: $CONTAINER_NAME"
        echo "Database:  $DB_NAME"
        echo "Host:      $DB_HOST:$DB_PORT"
        echo "Schema:    $SCHEMA"
        echo "File:      $(basename "$BACKUP_FILE")"
        echo "Size:      $(du -h "$BACKUP_FILE" | cut -f1)"
        [[ "$CLEAN_DB" == true ]] && echo "Action:    CLEAN + RESTORE (⚠️  DESTRUCTIVE)" || echo "Action:    RESTORE (overwrite)"
        [[ -n "$STOP_CONTAINER" ]] && echo "Stop:      $STOP_CONTAINER"
        echo "=================="
        echo ""

        read -p "Continue? [y/N]: " confirm
        [[ "$confirm" != "y" && "$confirm" != "Y" ]] && log_info "Cancelled" && exit 0
    fi

    # Stop target container if specified
    if [[ -n "$STOP_CONTAINER" ]]; then
        log_info "Stopping container: $STOP_CONTAINER"
        docker stop "$STOP_CONTAINER" || log_warning "Failed to stop $STOP_CONTAINER"
    fi

    # Create safety backup if doing clean restore
    if [[ "$CLEAN_DB" == true ]]; then
        log_info "Creating safety backup..."
        local SAFETY_FILE="$BACKUP_DIR/safety-$(date +%Y%m%d_%H%M%S).dump"
        local TEMP_SAFETY="$TEMP_DIR/safety.dump"

        if docker exec "$CONTAINER_NAME" \
            env PGPASSWORD="$DB_PASS" \
            pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -Fc -f "$TEMP_SAFETY"; then
            docker cp "$CONTAINER_NAME:$TEMP_SAFETY" "$SAFETY_FILE"
            docker exec "$CONTAINER_NAME" rm "$TEMP_SAFETY"
            log_success "Safety backup created: $(basename "$SAFETY_FILE")"
        else
            log_warning "Failed to create safety backup"
        fi
    fi

    # Clean database if requested
    if [[ "$CLEAN_DB" == true ]]; then
        log_info "Cleaning existing database..."
        docker exec "$CONTAINER_NAME" \
            env PGPASSWORD="$DB_PASS" \
            psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$ADMIN_DB" \
            -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$DB_NAME' AND pid <> pg_backend_pid();"

        docker exec "$CONTAINER_NAME" \
            env PGPASSWORD="$DB_PASS" \
            psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$ADMIN_DB" \
            -c "DROP DATABASE IF EXISTS \"$DB_NAME\";"

        docker exec "$CONTAINER_NAME" \
            env PGPASSWORD="$DB_PASS" \
            psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$ADMIN_DB" \
            -c "CREATE DATABASE \"$DB_NAME\" OWNER \"$DB_USER\";"

        log_success "Database cleaned successfully"
    fi

    # Perform restore
    log_info "Restoring database..."
    docker cp "$BACKUP_FILE" "$CONTAINER_NAME:$TEMP_RESTORE"

    local RESTORE_CMD="pg_restore -h $DB_HOST -p $DB_PORT -U $DB_USER -d $DB_NAME --no-owner --no-privileges --verbose"
    [[ "$CLEAN_DB" != true ]] && RESTORE_CMD="$RESTORE_CMD --clean"
    RESTORE_CMD="$RESTORE_CMD '$TEMP_RESTORE'"

    if docker exec "$CONTAINER_NAME" env PGPASSWORD="$DB_PASS" bash -c "$RESTORE_CMD"; then
        docker exec --user root "$CONTAINER_NAME" rm -f "$TEMP_RESTORE" || true
        local TABLE_COUNT=$(docker exec "$CONTAINER_NAME" env PGPASSWORD="$DB_PASS" \
            psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -t \
            -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = '$SCHEMA';" | tr -d ' ')
        echo ""
        log_success "Restore completed successfully!"
        log_info "Tables restored: $TABLE_COUNT"
    else
        log_error "Restore failed!"
        exit 1
    fi

    # Restart stopped container if any
    if [[ -n "$STOP_CONTAINER" ]]; then
        log_info "Restarting container: $STOP_CONTAINER"
        docker start "$STOP_CONTAINER" || log_warning "Failed to start $STOP_CONTAINER"
    fi
}

# ----- Backup Command -----
do_backup() {
    log_info "Starting PostgreSQL database backup..."
    log_info "Container: $CONTAINER_NAME"
    log_info "Database: $DB_NAME"
    log_info "Host: $DB_HOST:$DB_PORT"
    log_info "Schema: $SCHEMA"
    log_info "Backup directory: $BACKUP_DIR"
    log_info "Backup name: ${BACKUP_NAME:-$DB_NAME}"

    check_container
    check_database_connection
    create_backup_dir

    local success=true

    create_dump_backup || success=false
    create_sql_backup || success=false

    if [[ "$success" == true ]]; then
        create_backup_info
        cleanup_old_backups
        log_success "=== BACKUP COMPLETED ==="
        log_info "Time: $(date '+%Y-%m-%d %H:%M:%S')"
        log_info "Database: $DB_NAME"
        log_info "Container: $CONTAINER_NAME"
        log_success "=========================="
    else
        log_error "Backup partially failed!"
        exit 1
    fi
}

# ----- Parse Common Arguments -----
parse_common_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -c|--container) CONTAINER_NAME="$2"; shift 2 ;;
            -n|--db-name) DB_NAME="$2"; shift 2 ;;
            -u|--db-user) DB_USER="$2"; shift 2 ;;
            -p|--db-pass) DB_PASS="$2"; shift 2 ;;
            --host) DB_HOST="$2"; shift 2 ;;
            --port) DB_PORT="$2"; shift 2 ;;
            --admin-db) ADMIN_DB="$2"; shift 2 ;;
            --schema) SCHEMA="$2"; shift 2 ;;
            --temp-dir) TEMP_DIR="$2"; shift 2 ;;
            --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
            -r|--retention) RETENTION_DAYS="$2"; shift 2 ;;
            -f|--file-name) BACKUP_NAME="$2"; shift 2 ;;
            -s|--stop-container) STOP_CONTAINER="$2"; shift 2 ;;
            -y|--yes) SKIP_CONFIRM=true; shift ;;
            -d|--drop) CLEAN_DB=true; shift ;;
            -h|--help) return 1 ;;
            *) echo -e "${RED}Unknown option: $1${NC}"; return 1 ;;
        esac
    done

    # Validate required variables
    if [[ -z "$CONTAINER_NAME" || -z "$DB_NAME" || -z "$DB_USER" || -z "$DB_PASS" ]]; then
        log_error "Missing required database parameters."
        return 1
    fi

    # Validate temp directory exists
    if [[ ! -d "$TEMP_DIR" ]]; then
        log_error "Temp directory does not exist: $TEMP_DIR"
        return 1
    fi
}

# ----- Main Execution -----
COMMAND="$1"
shift || true

case "$COMMAND" in
    backup)
        if [[ "$1" == "-h" || "$1" == "--help" ]]; then
            print_backup_help
            exit 0
        fi
        parse_common_args "$@" || { print_backup_help; exit 1; }
        do_backup
        ;;
    restore)
        if [[ "$1" == "-h" || "$1" == "--help" ]]; then
            print_restore_help
            exit 0
        fi
        BACKUP_FILE="$1"
        shift
        parse_common_args "$@" || { print_restore_help; exit 1; }
        do_restore "$BACKUP_FILE"
        ;;
    -h|--help|"")
        print_help
        ;;
    *)
        log_error "Unknown command: $COMMAND"
        print_help
        exit 1
        ;;
esac
