#!/bin/bash

################################################################################
# Initial Setup Script for APPA Zero-Downtime Deployment
#
# This script helps set up the environment for the first time
#
# Usage:
#   ./setup.sh
################################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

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

echo "================================================"
echo "  APPA Zero-Downtime Deployment Setup"
echo "================================================"
echo ""

# Check prerequisites
log_info "Checking prerequisites..."

if ! command -v docker &> /dev/null; then
    log_error "Docker is not installed. Please install Docker first."
    exit 1
fi

if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
    log_error "Docker Compose is not installed. Please install Docker Compose first."
    exit 1
fi

log_success "Prerequisites check passed"
echo ""

# Create required directories
log_info "Creating required directories..."

mkdir -p backups/db
mkdir -p nginx/conf.d
mkdir -p nginx/ssl

if [ ! -d "/var/lib/appa/uploads" ]; then
    log_warning "/var/lib/appa/uploads doesn't exist"
    read -p "Create /var/lib/appa/uploads? (requires sudo) [y/N]: " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        sudo mkdir -p /var/lib/appa/uploads
        sudo chown -R $(whoami):$(whoami) /var/lib/appa/uploads
        log_success "Created /var/lib/appa/uploads"
    else
        log_warning "Skipping. You'll need to create this directory manually."
    fi
fi

log_success "Directories created"
echo ""

# Setup environment file
if [ ! -f .env ]; then
    log_info "Setting up environment file..."

    if [ -f .env.example ]; then
        cp .env.example .env
        log_success "Created .env file from .env.example"
        log_warning "Please edit .env file and fill in your actual values!"
        echo ""
        read -p "Press Enter to edit .env file now, or Ctrl+C to skip..."
        ${EDITOR:-nano} .env
    else
        log_error ".env.example not found. Cannot create .env file."
    fi
else
    log_info ".env file already exists, skipping creation"
fi

echo ""

# Make scripts executable
log_info "Making scripts executable..."
chmod +x deploy.sh migrate.sh monitor.sh setup.sh 2>/dev/null || true
log_success "Scripts are now executable"
echo ""

# Verify environment file
log_info "Verifying environment configuration..."

if [ -f .env ]; then
    # Check for placeholder values
    if grep -q "your_" .env; then
        log_warning "Found placeholder values in .env file"
        log_warning "Please update the following before deploying:"
        grep "your_" .env | cut -d'=' -f1 | sed 's/^/  - /'
        echo ""
    else
        log_success "No obvious placeholder values found in .env"
    fi
else
    log_error ".env file not found!"
    log_warning "You need to create .env file before deployment"
fi

echo ""

# Check external network
log_info "Checking Docker network 'local'..."
if ! docker network ls | grep -q "local"; then
    log_warning "External network 'local' not found"
    read -p "Create 'local' network? [y/N]: " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        docker network create local
        log_success "Created 'local' network"
    else
        log_warning "Skipping. You'll need to create it or update docker-compose.yml"
    fi
else
    log_success "Network 'local' exists"
fi

echo ""

# Summary
echo "================================================"
echo "  Setup Summary"
echo "================================================"
echo ""
echo "Next steps:"
echo ""
echo "1. Edit .env file with your actual values:"
echo "   nano .env"
echo ""
echo "2. Review and update docker-compose.yml if needed:"
echo "   nano docker-compose.yml"
echo ""
echo "3. Build and start services:"
echo "   docker compose build"
echo "   docker compose up -d"
echo ""
echo "4. Check service status:"
echo "   ./monitor.sh"
echo ""
echo "5. For deployments, use:"
echo "   ./migrate.sh --backup  # Run migrations"
echo "   ./deploy.sh            # Deploy with zero downtime"
echo ""
echo "================================================"
echo ""

log_success "Setup completed!"
log_info "Read README.md for detailed documentation"
