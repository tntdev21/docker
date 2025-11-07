#!/bin/bash

################################################################################
# Database Migration Script for Zero-Downtime Deployments
#
# This script handles database migrations safely during deployments:
# - Runs migrations before deploying new code
# - Ensures backward compatibility
# - Creates database backups before migrations
# - Supports rollback on failure
#
# Usage:
#   ./migrate.sh [options]
#
# Options:
#   --backup              Create backup before migration (recommended)
#   --no-backup           Skip backup creation
#   --dry-run             Show what would be migrated without applying
#   --rollback            Rollback last migration
#   --rollback-to=NAME    Rollback to specific migration
#
# Examples:
#   ./migrate.sh --backup                    # Run migrations with backup
#   ./migrate.sh --dry-run                   # Preview migrations
#   ./migrate.sh --rollback                  # Rollback last migration
################################################################################

set -e
set -o pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
COMPOSE_FILE="docker-compose.yml"
BACKEND_SERVICE="appa-backend"
BACKUP_DIR="./backups/db"
CREATE_BACKUP=false
DRY_RUN=false
ROLLBACK=false
ROLLBACK_TARGET=""

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Parse command line arguments
parse_args() {
    for arg in "$@"; do
        case $arg in
            --backup)
                CREATE_BACKUP=true
                shift
                ;;
            --no-backup)
                CREATE_BACKUP=false
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --rollback)
                ROLLBACK=true
                shift
                ;;
            --rollback-to=*)
                ROLLBACK=true
                ROLLBACK_TARGET="${arg#*=}"
                shift
                ;;
            --help)
                head -n 25 "$0" | grep "^#" | sed 's/^# //g'
                exit 0
                ;;
            *)
                log_error "Unknown argument: $arg"
                echo "Use --help for usage information"
                exit 1
                ;;
        esac
    done
}

# Check if backend service is running
check_backend() {
    log_info "Checking backend service..."

    if ! docker-compose ps "$BACKEND_SERVICE" | grep -q "Up"; then
        log_error "Backend service is not running"
        log_info "Starting backend service..."
        docker-compose up -d "$BACKEND_SERVICE"
        sleep 10
    fi

    log_success "Backend service is running"
}

# Create database backup
create_backup() {
    if [ "$CREATE_BACKUP" = false ]; then
        log_warning "Skipping backup (use --backup to enable)"
        return
    fi

    log_info "Creating database backup..."

    # Create backup directory
    mkdir -p "$BACKUP_DIR"

    # Get database credentials from environment
    local timestamp=$(date +%Y%m%d_%H%M%S)
    local backup_file="${BACKUP_DIR}/backup_${timestamp}.sql"

    # Create backup using pg_dump through docker
    docker-compose exec -T "$BACKEND_SERVICE" sh -c '
        PGPASSWORD="${DB_PASSWORD}" pg_dump \
            -h "${DB_HOST}" \
            -U "${DB_USERNAME}" \
            -d "${DB_NAME}" \
            --clean \
            --if-exists
    ' > "$backup_file"

    if [ $? -eq 0 ]; then
        # Compress backup
        gzip "$backup_file"
        log_success "Backup created: ${backup_file}.gz"

        # Keep only last 10 backups
        ls -t "${BACKUP_DIR}"/backup_*.sql.gz | tail -n +11 | xargs -r rm
        log_info "Old backups cleaned up (keeping last 10)"
    else
        log_error "Backup failed"
        return 1
    fi
}

# Show pending migrations (dry run)
show_pending_migrations() {
    log_info "Checking pending migrations..."

    docker-compose exec -T "$BACKEND_SERVICE" sh -c '
        npm run typeorm:migration:show 2>/dev/null || echo "No TypeORM migration command configured"
    '
}

# Run database migrations
run_migrations() {
    if [ "$DRY_RUN" = true ]; then
        log_info "DRY RUN: Showing pending migrations (not applying)"
        show_pending_migrations
        return 0
    fi

    log_info "Running database migrations..."

    # Run TypeORM migrations
    if docker-compose exec -T "$BACKEND_SERVICE" sh -c 'npm run typeorm:migration:run'; then
        log_success "Migrations completed successfully"
        return 0
    else
        log_error "Migration failed"
        return 1
    fi
}

# Rollback migrations
rollback_migrations() {
    log_warning "Rolling back database migrations..."

    if [ -n "$ROLLBACK_TARGET" ]; then
        log_info "Rolling back to migration: $ROLLBACK_TARGET"
        docker-compose exec -T "$BACKEND_SERVICE" sh -c \
            "npm run typeorm:migration:revert -- -t $ROLLBACK_TARGET"
    else
        log_info "Rolling back last migration"
        docker-compose exec -T "$BACKEND_SERVICE" sh -c \
            'npm run typeorm:migration:revert'
    fi

    if [ $? -eq 0 ]; then
        log_success "Rollback completed"
    else
        log_error "Rollback failed"
        return 1
    fi
}

# Verify migration status
verify_migration_status() {
    log_info "Verifying migration status..."

    docker-compose exec -T "$BACKEND_SERVICE" sh -c '
        npm run typeorm:migration:show
    '

    log_success "Migration status verified"
}

# Restore database from backup
restore_from_backup() {
    local backup_file=$1

    if [ ! -f "$backup_file" ]; then
        log_error "Backup file not found: $backup_file"
        return 1
    fi

    log_warning "Restoring database from backup: $backup_file"

    # Decompress if gzipped
    if [[ "$backup_file" == *.gz ]]; then
        gunzip -c "$backup_file" | docker-compose exec -T "$BACKEND_SERVICE" sh -c '
            PGPASSWORD="${DB_PASSWORD}" psql \
                -h "${DB_HOST}" \
                -U "${DB_USERNAME}" \
                -d "${DB_NAME}"
        '
    else
        cat "$backup_file" | docker-compose exec -T "$BACKEND_SERVICE" sh -c '
            PGPASSWORD="${DB_PASSWORD}" psql \
                -h "${DB_HOST}" \
                -U "${DB_USERNAME}" \
                -d "${DB_NAME}"
        '
    fi

    if [ $? -eq 0 ]; then
        log_success "Database restored successfully"
    else
        log_error "Database restore failed"
        return 1
    fi
}

# Main migration function
main() {
    parse_args "$@"

    log_info "================================================"
    log_info "Database Migration Script"
    log_info "================================================"

    # Check prerequisites
    check_backend

    if [ "$ROLLBACK" = true ]; then
        # Rollback mode
        log_warning "ROLLBACK MODE ACTIVATED"

        if [ "$CREATE_BACKUP" = true ]; then
            create_backup
        fi

        if ! rollback_migrations; then
            log_error "Rollback failed"
            exit 1
        fi
    else
        # Normal migration mode
        if [ "$DRY_RUN" = true ]; then
            log_info "DRY RUN MODE"
        fi

        # Create backup if requested
        if [ "$CREATE_BACKUP" = true ]; then
            if ! create_backup; then
                log_error "Backup failed, aborting migration"
                exit 1
            fi
        fi

        # Run migrations
        if ! run_migrations; then
            log_error "Migration failed"

            if [ "$CREATE_BACKUP" = true ]; then
                log_warning "You can restore from backup:"
                log_info "Latest backup: $(ls -t ${BACKUP_DIR}/backup_*.sql.gz | head -n1)"
            fi

            exit 1
        fi
    fi

    # Verify final state
    verify_migration_status

    log_success "Migration script completed successfully"
}

# Run main function
main "$@"
