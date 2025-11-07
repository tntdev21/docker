#!/bin/bash

################################################################################
# Service Monitoring Script
#
# Monitors health and status of all services in the stack
#
# Usage:
#   ./monitor.sh [options]
#
# Options:
#   --watch              Continuous monitoring (refreshes every 5 seconds)
#   --alerts             Check for issues and send alerts
#   --health-only        Show only health status
#   --json               Output in JSON format
#
# Examples:
#   ./monitor.sh                # Single check
#   ./monitor.sh --watch        # Continuous monitoring
#   ./monitor.sh --alerts       # Check and alert on issues
################################################################################

set -o pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
WATCH_MODE=false
ALERTS_MODE=false
HEALTH_ONLY=false
JSON_OUTPUT=false
REFRESH_INTERVAL=5

# Parse arguments
parse_args() {
    for arg in "$@"; do
        case $arg in
            --watch)
                WATCH_MODE=true
                shift
                ;;
            --alerts)
                ALERTS_MODE=true
                shift
                ;;
            --health-only)
                HEALTH_ONLY=true
                shift
                ;;
            --json)
                JSON_OUTPUT=true
                shift
                ;;
            --help)
                head -n 20 "$0" | grep "^#" | sed 's/^# //g'
                exit 0
                ;;
            *)
                echo "Unknown argument: $arg"
                echo "Use --help for usage information"
                exit 1
                ;;
        esac
    done
}

# Get service health status
get_health_status() {
    local service=$1
    local container_id=$(docker-compose ps -q "$service" 2>/dev/null | head -n1)

    if [ -z "$container_id" ]; then
        echo "not_running"
        return
    fi

    local health=$(docker inspect --format='{{.State.Health.Status}}' "$container_id" 2>/dev/null || echo "none")

    if [ "$health" = "none" ]; then
        # No health check defined, check if running
        if docker inspect --format='{{.State.Status}}' "$container_id" 2>/dev/null | grep -q "running"; then
            echo "running"
        else
            echo "stopped"
        fi
    else
        echo "$health"
    fi
}

# Get service uptime
get_uptime() {
    local service=$1
    local container_id=$(docker-compose ps -q "$service" 2>/dev/null | head -n1)

    if [ -z "$container_id" ]; then
        echo "N/A"
        return
    fi

    docker inspect --format='{{.State.StartedAt}}' "$container_id" 2>/dev/null | xargs -I {} date -d {} +%s 2>/dev/null | \
        xargs -I {} echo $(($(date +%s) - {})) | \
        awk '{printf "%dd %dh %dm", $1/86400, ($1%86400)/3600, ($1%3600)/60}'
}

# Get container resource usage
get_resource_usage() {
    local service=$1
    local container_id=$(docker-compose ps -q "$service" 2>/dev/null | head -n1)

    if [ -z "$container_id" ]; then
        echo "N/A"
        return
    fi

    docker stats --no-stream --format "{{.CPUPerc}} / {{.MemUsage}}" "$container_id" 2>/dev/null
}

# Format health status with color
format_health() {
    local status=$1

    case $status in
        healthy|running)
            echo -e "${GREEN}✓ $status${NC}"
            ;;
        unhealthy)
            echo -e "${RED}✗ $status${NC}"
            ;;
        starting)
            echo -e "${YELLOW}⟳ $status${NC}"
            ;;
        not_running|stopped)
            echo -e "${RED}⊘ $status${NC}"
            ;;
        *)
            echo -e "${YELLOW}? $status${NC}"
            ;;
    esac
}

# Display service status
display_status() {
    clear
    echo "================================================"
    echo "  APPA Application Stack - Service Monitor"
    echo "  $(date '+%Y-%m-%d %H:%M:%S')"
    echo "================================================"
    echo ""

    # Services to monitor
    local services=("nginx" "appa-backend" "appa-admin" "appa-worker")

    printf "%-20s %-20s %-15s %-25s\n" "SERVICE" "HEALTH" "UPTIME" "RESOURCES"
    echo "--------------------------------------------------------------------------------"

    for service in "${services[@]}"; do
        local health=$(get_health_status "$service")
        local uptime=$(get_uptime "$service")
        local resources=$(get_resource_usage "$service")

        if [ "$JSON_OUTPUT" = true ]; then
            echo "{\"service\":\"$service\",\"health\":\"$health\",\"uptime\":\"$uptime\",\"resources\":\"$resources\"}"
        else
            printf "%-20s " "$service"
            format_health "$health"
            printf " %-15s %-25s\n" "$uptime" "$resources"
        fi
    done

    if [ "$HEALTH_ONLY" = false ] && [ "$JSON_OUTPUT" = false ]; then
        echo ""
        echo "================================================"
        echo "  Quick Stats"
        echo "================================================"

        # Container count
        local total_containers=$(docker-compose ps | grep -c "Up" || echo "0")
        echo "Running Containers: $total_containers"

        # Docker disk usage
        echo ""
        echo "Docker Disk Usage:"
        docker system df

        echo ""
        echo "================================================"
        echo "  Recent Logs (Last 5 entries)"
        echo "================================================"

        # Show recent errors from backend
        docker-compose logs --tail=5 appa-backend 2>/dev/null | grep -i error || echo "No recent errors"
    fi

    if [ "$WATCH_MODE" = true ]; then
        echo ""
        echo "Refreshing in ${REFRESH_INTERVAL}s... (Ctrl+C to stop)"
    fi
}

# Check for issues and alert
check_alerts() {
    local issues_found=false
    local services=("nginx" "appa-backend" "appa-admin" "appa-worker")

    echo "Checking for issues..."
    echo ""

    for service in "${services[@]}"; do
        local health=$(get_health_status "$service")

        case $health in
            unhealthy)
                echo -e "${RED}ALERT: $service is unhealthy${NC}"
                issues_found=true
                docker-compose logs --tail=20 "$service"
                echo ""
                ;;
            not_running|stopped)
                echo -e "${RED}ALERT: $service is not running${NC}"
                issues_found=true
                ;;
            starting)
                echo -e "${YELLOW}WARNING: $service is still starting${NC}"
                ;;
        esac
    done

    # Check disk space
    local disk_usage=$(df -h / | awk 'NR==2 {print $5}' | sed 's/%//')
    if [ "$disk_usage" -gt 85 ]; then
        echo -e "${RED}ALERT: Disk usage is ${disk_usage}% (threshold: 85%)${NC}"
        issues_found=true
    fi

    # Check memory usage
    local mem_usage=$(free | grep Mem | awk '{print int($3/$2 * 100)}')
    if [ "$mem_usage" -gt 90 ]; then
        echo -e "${YELLOW}WARNING: Memory usage is ${mem_usage}%${NC}"
    fi

    if [ "$issues_found" = false ]; then
        echo -e "${GREEN}All systems operational${NC}"
    fi
}

# Main function
main() {
    parse_args "$@"

    if [ "$ALERTS_MODE" = true ]; then
        check_alerts
        exit 0
    fi

    if [ "$WATCH_MODE" = true ]; then
        while true; do
            display_status
            sleep $REFRESH_INTERVAL
        done
    else
        display_status
    fi
}

# Run main
main "$@"
