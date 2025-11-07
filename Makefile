# Makefile for APPA Zero-Downtime Deployment
# Provides convenient shortcuts for common operations

.PHONY: help setup build up down restart logs status monitor deploy migrate backup clean

# Default target
.DEFAULT_GOAL := help

help: ## Show this help message
	@echo "APPA Zero-Downtime Deployment - Available Commands"
	@echo "=================================================="
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make \033[36m<target>\033[0m\n"} /^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2 } /^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } ' $(MAKEFILE_LIST)

##@ Setup Commands

setup: ## Run initial setup
	@./setup.sh

env: ## Create .env file from template
	@if [ ! -f .env ]; then \
		cp .env.example .env; \
		echo "Created .env file. Please edit it with your values."; \
	else \
		echo ".env file already exists"; \
	fi

##@ Docker Commands

build: ## Build all Docker images
	docker compose build

build-backend: ## Build only backend image
	docker compose build appa-backend

build-admin: ## Build only admin frontend image
	docker compose build appa-admin

build-worker: ## Build only worker frontend image
	docker compose build appa-worker

up: ## Start all services
	docker compose up -d

down: ## Stop all services
	docker compose down

restart: ## Restart all services
	docker compose restart

restart-backend: ## Restart only backend
	docker compose restart appa-backend

restart-admin: ## Restart only admin frontend
	docker compose restart appa-admin

restart-worker: ## Restart only worker frontend
	docker compose restart appa-worker

##@ Monitoring Commands

status: ## Show service status
	docker compose ps

logs: ## Show logs for all services (follow mode)
	docker compose logs -f

logs-backend: ## Show backend logs
	docker compose logs -f appa-backend

logs-admin: ## Show admin logs
	docker compose logs -f appa-admin

logs-worker: ## Show worker logs
	docker compose logs -f appa-worker

logs-nginx: ## Show nginx logs
	docker compose logs -f nginx

monitor: ## Run monitoring dashboard
	@./monitor.sh

monitor-watch: ## Run monitoring dashboard in watch mode
	@./monitor.sh --watch

monitor-alerts: ## Check for alerts
	@./monitor.sh --alerts

stats: ## Show resource usage statistics
	docker stats

##@ Deployment Commands

deploy: ## Deploy with zero downtime (all services)
	@./deploy.sh

deploy-backend: ## Deploy only backend with zero downtime
	@./deploy.sh --service=appa-backend

deploy-admin: ## Deploy only admin frontend
	@./deploy.sh --service=appa-admin

deploy-worker: ## Deploy only worker frontend
	@./deploy.sh --service=appa-worker

deploy-skip-build: ## Deploy without rebuilding images
	@./deploy.sh --skip-build

##@ Database Commands

migrate: ## Run database migrations with backup
	@./migrate.sh --backup

migrate-dry-run: ## Preview pending migrations
	@./migrate.sh --dry-run

migrate-no-backup: ## Run migrations without backup (not recommended)
	@./migrate.sh --no-backup

migrate-rollback: ## Rollback last migration
	@./migrate.sh --rollback --backup

backup: ## Create database backup
	@./migrate.sh --backup --dry-run

##@ Utility Commands

shell-backend: ## Open shell in backend container
	docker compose exec appa-backend sh

shell-admin: ## Open shell in admin container
	docker compose exec appa-admin sh

shell-worker: ## Open shell in worker container
	docker compose exec appa-worker sh

shell-nginx: ## Open shell in nginx container
	docker compose exec nginx sh

inspect-backend: ## Inspect backend container
	docker compose exec appa-backend env

test-health: ## Test health endpoints
	@echo "Testing health endpoints..."
	@echo "Nginx health:"
	@curl -sf http://localhost/health || echo "FAILED"
	@echo "\nBackend health:"
	@curl -sf http://localhost:7007/health || echo "FAILED (or not exposed)"

##@ Maintenance Commands

clean: ## Clean up stopped containers and unused images
	docker compose down
	docker system prune -f

clean-all: ## Clean up everything (including volumes) - DANGEROUS!
	@echo "WARNING: This will remove all containers, images, and volumes!"
	@read -p "Are you sure? (yes/NO): " confirm; \
	if [ "$$confirm" = "yes" ]; then \
		docker compose down -v; \
		docker system prune -af; \
	else \
		echo "Cancelled"; \
	fi

clean-images: ## Remove old tagged images
	@for service in appa-backend appa-admin appa-worker; do \
		docker images $$service --format "{{.Tag}}" | grep "^v" | sort -r | tail -n +4 | \
		xargs -I {} docker rmi $$service:{} 2>/dev/null || true; \
	done
	@echo "Old images cleaned up"

update: ## Pull latest base images
	docker compose pull

##@ Development Commands

dev-up: ## Start in development mode
	docker compose -f docker-compose.yml -f docker-compose.override.yml up -d

dev-logs: ## Show development logs
	docker compose -f docker-compose.yml -f docker-compose.override.yml logs -f

dev-down: ## Stop development environment
	docker compose -f docker-compose.yml -f docker-compose.override.yml down

##@ Quick Operations

quick-deploy: build deploy ## Build and deploy in one command

quick-update: migrate deploy ## Run migrations and deploy

quick-restart: down up ## Full restart (down then up)

##@ Information

version: ## Show version information
	@echo "Docker version:"
	@docker --version
	@echo "\nDocker Compose version:"
	@docker compose version || docker-compose --version
	@echo "\nService images:"
	@docker compose images

disk-usage: ## Show Docker disk usage
	docker system df -v

network-info: ## Show network information
	docker network ls
	@echo "\nappa-network details:"
	@docker network inspect appa-network 2>/dev/null || echo "Network not created yet"
