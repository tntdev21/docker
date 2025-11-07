#!/bin/bash

################################################################################
# Zero-Downtime Deployment Script for APPA Application
#
# This script performs a rolling update deployment with the following features:
# - Builds new images with version tags
# - Scales up new containers alongside old ones
# - Waits for health checks to pass
# - Gradually shifts traffic to new containers
# - Scales down old containers
# - Automatic rollback on failure
#
# Usage:
#   ./deploy.sh [service-name] [options]
#
# Options:
#   --service=SERVICE    Deploy only specified service (backend|admin|worker)
#   --skip-build         Skip the build step
#   --no-rollback        Disable automatic rollback on failure
#   --timeout=SECONDS    Health check timeout (default: 120)
#
# Examples:
#   ./deploy.sh                           # Deploy all services
#   ./deploy.sh --service=backend         # Deploy only backend
#   ./deploy.sh --skip-build              # Deploy without rebuilding
################################################################################

set -e  # Exit on error
set -o pipefail  # Catch errors in pipes

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
COMPOSE_FILE="docker-compose.yml"
HEALTH_CHECK_TIMEOUT=120
HEALTH_CHECK_INTERVAL=5
SCALE_UP_REPLICAS=2
ENABLE_ROLLBACK=true
SKIP_BUILD=false
TARGET_SERVICE=""
DEPLOYMENT_TAG="v$(date +%Y%m%d-%H%M%S)"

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
            --service=*)
                TARGET_SERVICE="${arg#*=}"
                shift
                ;;
            --skip-build)
                SKIP_BUILD=true
                shift
                ;;
            --no-rollback)
                ENABLE_ROLLBACK=false
                shift
                ;;
            --timeout=*)
                HEALTH_CHECK_TIMEOUT="${arg#*=}"
                shift
                ;;
            --help)
                head -n 30 "$0" | grep "^#" | sed 's/^# //g'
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

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed"
        exit 1
    fi

    if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
        log_error "Docker Compose is not installed"
        exit 1
    fi

    if [ ! -f "$COMPOSE_FILE" ]; then
        log_error "docker-compose.yml not found"
        exit 1
    fi

    log_success "Prerequisites check passed"
}

# Get list of services to deploy
get_services() {
    if [ -n "$TARGET_SERVICE" ]; then
        echo "$TARGET_SERVICE"
    else
        echo "appa-backend appa-admin appa-worker"
    fi
}

# Build images with version tags
build_images() {
    if [ "$SKIP_BUILD" = true ]; then
        log_info "Skipping build step (--skip-build flag set)"
        return
    fi

    log_info "Building images with tag: $DEPLOYMENT_TAG"

    for service in $(get_services); do
        log_info "Building $service..."
        docker-compose build "$service"

        # Tag the image with deployment version
        local image_name="${service}:latest"
        docker tag "$image_name" "${service}:${DEPLOYMENT_TAG}"

        log_success "Built and tagged $service:$DEPLOYMENT_TAG"
    done
}

# Wait for service to be healthy
wait_for_health() {
    local service=$1
    local timeout=$HEALTH_CHECK_TIMEOUT
    local elapsed=0

    log_info "Waiting for $service to be healthy (timeout: ${timeout}s)..."

    while [ $elapsed -lt $timeout ]; do
        local health_status=$(docker inspect --format='{{.State.Health.Status}}' \
            $(docker-compose ps -q "$service" 2>/dev/null | head -n1) 2>/dev/null || echo "none")

        if [ "$health_status" = "healthy" ]; then
            log_success "$service is healthy"
            return 0
        elif [ "$health_status" = "none" ]; then
            # Service doesn't have health check, verify it's running
            if docker-compose ps "$service" | grep -q "Up"; then
                log_success "$service is running (no health check defined)"
                return 0
            fi
        fi

        sleep $HEALTH_CHECK_INTERVAL
        elapsed=$((elapsed + HEALTH_CHECK_INTERVAL))
        echo -n "."
    done

    echo ""
    log_error "$service failed to become healthy within ${timeout}s"
    return 1
}

# Capture current state for rollback
capture_state() {
    log_info "Capturing current deployment state..."

    # Save current container IDs
    for service in $(get_services); do
        docker-compose ps -q "$service" > "/tmp/${service}_old_containers.txt" 2>/dev/null || true
    done

    log_success "State captured for potential rollback"
}

# Rollback to previous state
rollback() {
    if [ "$ENABLE_ROLLBACK" = false ]; then
        log_warning "Rollback is disabled (--no-rollback flag set)"
        return
    fi

    log_warning "Initiating rollback..."

    for service in $(get_services); do
        local old_containers_file="/tmp/${service}_old_containers.txt"

        if [ -f "$old_containers_file" ]; then
            log_info "Rolling back $service..."

            # Scale back to old containers
            docker-compose up -d --no-deps --scale "${service}=${SCALE_UP_REPLICAS}" "$service"

            # Remove failed new containers
            docker-compose ps -q "$service" | while read container_id; do
                if ! grep -q "$container_id" "$old_containers_file"; then
                    docker stop "$container_id" 2>/dev/null || true
                    docker rm "$container_id" 2>/dev/null || true
                fi
            done

            rm "$old_containers_file"
            log_success "$service rolled back"
        fi
    done

    log_success "Rollback completed"
}

# Deploy a single service with zero downtime
deploy_service() {
    local service=$1

    log_info "================================================"
    log_info "Deploying $service with zero downtime"
    log_info "================================================"

    # Step 1: Scale up with new containers alongside old ones
    log_info "Step 1: Scaling up new containers for $service..."
    local new_scale=$((SCALE_UP_REPLICAS * 2))
    docker-compose up -d --no-deps --scale "${service}=${new_scale}" --no-recreate "$service"

    # Step 2: Wait for new containers to be healthy
    log_info "Step 2: Waiting for new containers to be healthy..."
    sleep 10  # Give containers time to start

    if ! wait_for_health "$service"; then
        log_error "New containers for $service failed health check"
        return 1
    fi

    # Step 3: Gradually remove old containers
    log_info "Step 3: Removing old containers for $service..."

    # Get list of old container IDs
    local old_containers_file="/tmp/${service}_old_containers.txt"
    if [ -f "$old_containers_file" ]; then
        # Remove old containers one by one with delay
        while read container_id; do
            if [ -n "$container_id" ]; then
                log_info "Stopping old container: $container_id"
                docker stop "$container_id" 2>/dev/null || true
                docker rm "$container_id" 2>/dev/null || true
                sleep 5  # Delay between removing containers
            fi
        done < "$old_containers_file"
        rm "$old_containers_file"
    fi

    # Step 4: Scale back to desired replica count
    log_info "Step 4: Scaling back to $SCALE_UP_REPLICAS replicas..."
    docker-compose up -d --no-deps --scale "${service}=${SCALE_UP_REPLICAS}" "$service"

    # Step 5: Final health check
    log_info "Step 5: Final health check for $service..."
    if ! wait_for_health "$service"; then
        log_error "Final health check failed for $service"
        return 1
    fi

    log_success "$service deployed successfully"
    return 0
}

# Clean up old images
cleanup_old_images() {
    log_info "Cleaning up old images..."

    # Remove dangling images
    docker image prune -f

    # Keep only last 3 tagged versions
    for service in $(get_services); do
        docker images "${service}" --format "{{.Tag}}" | grep "^v" | sort -r | tail -n +4 | while read tag; do
            log_info "Removing old image: ${service}:${tag}"
            docker rmi "${service}:${tag}" 2>/dev/null || true
        done
    done

    log_success "Cleanup completed"
}

# Main deployment function
main() {
    parse_args "$@"

    log_info "================================================"
    log_info "Starting Zero-Downtime Deployment"
    log_info "Deployment Tag: $DEPLOYMENT_TAG"
    log_info "Services: $(get_services)"
    log_info "================================================"

    # Check prerequisites
    check_prerequisites

    # Capture current state for potential rollback
    capture_state

    # Build new images
    if ! build_images; then
        log_error "Build failed"
        exit 1
    fi

    # Deploy each service
    local deployment_failed=false
    for service in $(get_services); do
        if ! deploy_service "$service"; then
            log_error "Deployment failed for $service"
            deployment_failed=true
            break
        fi
    done

    # Handle deployment failure
    if [ "$deployment_failed" = true ]; then
        log_error "Deployment failed"
        rollback
        exit 1
    fi

    # Clean up old images
    cleanup_old_images

    # Final verification
    log_info "================================================"
    log_info "Deployment Summary"
    log_info "================================================"
    docker-compose ps

    log_success "Zero-downtime deployment completed successfully!"
    log_info "Deployment tag: $DEPLOYMENT_TAG"
}

# Trap errors and perform rollback
trap 'log_error "Deployment interrupted"; rollback; exit 1' INT TERM ERR

# Run main function
main "$@"
