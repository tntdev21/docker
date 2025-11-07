# Zero-Downtime Deployment Setup for APPA Application

This repository contains a complete zero-downtime deployment solution for the APPA application stack, including backend API, admin frontend, and worker frontend.

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Deployment Strategies](#deployment-strategies)
- [Configuration](#configuration)
- [Monitoring and Health Checks](#monitoring-and-health-checks)
- [Troubleshooting](#troubleshooting)
- [Best Practices](#best-practices)

## Overview

This setup provides:

- **Zero-downtime deployments** using rolling updates
- **Load balancing** with Nginx reverse proxy
- **Health checks** for all services
- **Automatic rollback** on deployment failures
- **Database migration management** with backup/restore
- **Horizontal scaling** support
- **Graceful shutdown** handling

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                     Nginx (Port 80)                     │
│            Load Balancer & Reverse Proxy                │
└─────┬──────────────┬────────────────┬──────────────────┘
      │              │                │
      │              │                │
      ▼              ▼                ▼
┌──────────┐  ┌──────────┐    ┌──────────┐
│ Backend  │  │  Admin   │    │  Worker  │
│ (x2)     │  │  (x2)    │    │  (x2)    │
│ :7007    │  │  :80     │    │  :80     │
└────┬─────┘  └──────────┘    └──────────┘
     │
     ├─────► PostgreSQL (pg_basic)
     └─────► Redis (redisBinh)
```

### Components

1. **Nginx**: Reverse proxy and load balancer
   - Routes traffic to backend API, admin, and worker frontends
   - Performs health checks
   - Handles SSL termination (when configured)
   - Caches static assets

2. **Backend (appa-backend)**: Node.js API server
   - Runs 2 replicas for high availability
   - Health check endpoint: `/health`
   - Graceful shutdown: 30s timeout
   - Auto-restart on failure

3. **Admin Frontend (appa-admin)**: React/Vite application
   - Runs 2 replicas
   - Served by Nginx
   - Static asset caching

4. **Worker Frontend (appa-worker)**: React/Vite application
   - Runs 2 replicas
   - Served by Nginx
   - Static asset caching

## Prerequisites

- Docker 20.10+
- Docker Compose 2.0+ (or `docker compose` plugin)
- 4GB+ RAM recommended
- Linux/macOS (Windows WSL2 supported)

### Verify Prerequisites

```bash
# Check Docker version
docker --version

# Check Docker Compose version
docker compose version
# or
docker-compose --version

# Check available memory
free -h
```

## Quick Start

### 1. Initial Setup

```bash
# Clone repository (if not already done)
git clone <your-repo-url>
cd docker

# Create required directories
mkdir -p /var/lib/appa/uploads
mkdir -p backups/db

# Set permissions
sudo chown -R $(whoami):$(whoami) /var/lib/appa/uploads
```

### 2. Configure Environment Variables

Create a `.env` file in the project root (this file should be in `.gitignore`):

```bash
# Database credentials
DB_USERNAME=your_db_user
DB_PASSWORD=your_db_password

# JWT secrets
JWT_SECRET=your_jwt_secret_here
SESSION_SECRET=your_session_secret_here
URL_SIGNING_SECRET=your_url_signing_secret

# API keys
LOCATIONIQ_API_KEY=your_locationiq_key

# Telegram configuration
TELEGRAM_BOT_TOKEN_FOR_THIS_APP=your_bot_token
TELEGRAM_WEBHOOK_SECRET=your_webhook_secret
TELE_WEBHOOK_URL=https://api.appa.com.vn/telegram/webhook

# Zalo configuration
ZALO_APP_ID=your_zalo_app_id
ZALO_APP_SECRET=your_zalo_app_secret
ZALO_CALLBACK_URL=https://api.appa.com.vn/zalo/callback

# URLs
FRONTEND_URL=https://appa.com.vn
ADMIN_URL=https://admin.appa.com.vn
WORKER_URL=https://worker.appa.com.vn
BACKEND_PUBLIC_URL=https://api.appa.com.vn
COOKIE_DOMAIN=.appa.com.vn

# Other
BLOB_READ_WRITE_TOKEN=your_blob_token
FIRST_DEPLOYMENT=false
```

### 3. Initial Deployment

```bash
# Build all images
docker compose build

# Start all services
docker compose up -d

# Check service status
docker compose ps

# View logs
docker compose logs -f
```

### 4. Verify Deployment

```bash
# Check health endpoints
curl http://localhost/health                    # Nginx health
curl http://localhost:7007/health               # Backend health (if exposed)

# Check running containers
docker compose ps

# Check logs for errors
docker compose logs --tail=50 appa-backend
docker compose logs --tail=50 appa-admin
docker compose logs --tail=50 appa-worker
```

## Deployment Strategies

### Rolling Update Deployment (Recommended)

Use the provided `deploy.sh` script for automated zero-downtime deployments:

```bash
# Deploy all services with zero downtime
./deploy.sh

# Deploy specific service only
./deploy.sh --service=backend

# Deploy without rebuilding (use existing images)
./deploy.sh --skip-build

# Deploy with custom health check timeout
./deploy.sh --timeout=180

# Disable automatic rollback
./deploy.sh --no-rollback
```

#### How Rolling Updates Work

1. **Build Phase**: New images are built with timestamp tags
2. **Scale Up**: New containers start alongside old ones (4 total: 2 old + 2 new)
3. **Health Check**: Wait for new containers to pass health checks
4. **Traffic Shift**: Nginx automatically routes to healthy containers
5. **Scale Down**: Old containers are gracefully stopped one at a time
6. **Verification**: Final health check confirms deployment success

### Manual Deployment

For manual control over the deployment process:

```bash
# Step 1: Build new images
docker compose build

# Step 2: Scale up with new containers (4 replicas total)
docker compose up -d --no-deps --scale appa-backend=4 appa-backend

# Step 3: Wait for health checks
sleep 30

# Step 4: Scale back to desired count (removes old containers)
docker compose up -d --no-deps --scale appa-backend=2 appa-backend

# Repeat for other services
docker compose up -d --no-deps --scale appa-admin=4 appa-admin
sleep 20
docker compose up -d --no-deps --scale appa-admin=2 appa-admin

docker compose up -d --no-deps --scale appa-worker=4 appa-worker
sleep 20
docker compose up -d --no-deps --scale appa-worker=2 appa-worker
```

## Database Migrations

### Running Migrations

Use the `migrate.sh` script for safe database migrations:

```bash
# Run migrations with automatic backup
./migrate.sh --backup

# Preview migrations without applying (dry run)
./migrate.sh --dry-run

# Run migrations without backup (not recommended for production)
./migrate.sh --no-backup
```

### Migration Best Practices

1. **Always Create Backups**: Use `--backup` flag in production
2. **Test Migrations**: Use `--dry-run` to preview changes
3. **Run Before Deployment**: Migrations should complete before deploying new code
4. **Backward Compatibility**: Ensure migrations are backward compatible with running code
5. **Rollback Plan**: Keep backups for quick recovery

### Rolling Back Migrations

```bash
# Rollback last migration
./migrate.sh --rollback --backup

# Rollback to specific migration
./migrate.sh --rollback-to=MigrationName --backup

# Manually restore from backup
gunzip -c backups/db/backup_20240101_120000.sql.gz | docker compose exec -T appa-backend sh -c '
    PGPASSWORD="${DB_PASSWORD}" psql -h "${DB_HOST}" -U "${DB_USERNAME}" -d "${DB_NAME}"
'
```

## Configuration

### Scaling Services

Adjust replica counts in `docker-compose.yml`:

```yaml
deploy:
  replicas: 3  # Change from 2 to 3 for more capacity
```

Apply changes:

```bash
docker compose up -d --scale appa-backend=3
```

### Health Check Configuration

Customize health check parameters:

```yaml
healthcheck:
  test: ["CMD", "wget", "--quiet", "--tries=1", "--spider", "http://localhost:7007/health"]
  interval: 15s      # How often to check
  timeout: 5s        # Max time for check
  retries: 5         # Failures before unhealthy
  start_period: 40s  # Grace period on startup
```

### Graceful Shutdown

Configure shutdown timeout:

```yaml
stop_grace_period: 30s  # Time to wait before force kill
```

Ensure your application handles SIGTERM properly:

```javascript
// Node.js example
process.on('SIGTERM', async () => {
  console.log('SIGTERM received, shutting down gracefully');
  await server.close();
  await database.disconnect();
  process.exit(0);
});
```

## Monitoring and Health Checks

### Service Health Status

```bash
# Check all services
docker compose ps

# Check specific service health
docker inspect --format='{{.State.Health.Status}}' $(docker compose ps -q appa-backend | head -n1)

# Watch service health in real-time
watch -n 2 'docker compose ps'
```

### Logs and Debugging

```bash
# View all logs
docker compose logs -f

# View specific service logs
docker compose logs -f appa-backend

# View last 100 lines
docker compose logs --tail=100 appa-backend

# Search logs for errors
docker compose logs appa-backend | grep ERROR

# View Nginx access logs
docker compose exec nginx tail -f /var/log/nginx/backend-access.log
```

### Nginx Status

```bash
# Check Nginx configuration
docker compose exec nginx nginx -t

# Reload Nginx configuration
docker compose exec nginx nginx -s reload

# View Nginx error logs
docker compose exec nginx cat /var/log/nginx/error.log
```

## Troubleshooting

### Deployment Failed

1. **Check service health**:
   ```bash
   docker compose ps
   docker inspect --format='{{.State.Health}}' <container_id>
   ```

2. **Review logs**:
   ```bash
   docker compose logs --tail=100 appa-backend
   ```

3. **Rollback automatically** (if using deploy.sh):
   - Script will rollback automatically on failure

4. **Manual rollback**:
   ```bash
   docker compose down
   docker compose up -d
   ```

### Service Won't Start

1. **Check dependencies**:
   ```bash
   # Ensure database is running
   docker compose ps pg_basic

   # Ensure Redis is running
   docker compose ps redisBinh
   ```

2. **Check environment variables**:
   ```bash
   docker compose config
   ```

3. **Check disk space**:
   ```bash
   df -h
   docker system df
   ```

4. **Clean up if needed**:
   ```bash
   docker system prune -a
   ```

### Health Check Failing

1. **Increase timeout**:
   ```yaml
   healthcheck:
     timeout: 10s        # Increase from 5s
     start_period: 60s   # Increase grace period
   ```

2. **Check health endpoint**:
   ```bash
   docker compose exec appa-backend wget -O- http://localhost:7007/health
   ```

3. **Review startup logs**:
   ```bash
   docker compose logs --tail=200 appa-backend
   ```

### Database Connection Issues

1. **Check network**:
   ```bash
   docker compose exec appa-backend ping pg_basic
   ```

2. **Verify credentials**:
   ```bash
   docker compose exec appa-backend env | grep DB_
   ```

3. **Test connection**:
   ```bash
   docker compose exec appa-backend sh -c '
     PGPASSWORD="${DB_PASSWORD}" psql -h "${DB_HOST}" -U "${DB_USERNAME}" -d "${DB_NAME}" -c "SELECT 1"
   '
   ```

## Best Practices

### Security

1. **Never commit secrets**: Use `.env` file for sensitive data
2. **Run as non-root**: Containers use `nodejs` user (already configured)
3. **Keep images updated**: Regularly update base images
4. **Use SSL/TLS**: Configure HTTPS in production (add SSL certificates to Nginx)
5. **Limit permissions**: Directories use 755 instead of 777

### Performance

1. **Enable caching**: Nginx caches static assets
2. **Use connection pooling**: Keep-alive connections enabled
3. **Monitor resources**:
   ```bash
   docker stats
   ```
4. **Optimize images**: Multi-stage builds reduce image size

### Reliability

1. **Always backup before migrations**: Use `./migrate.sh --backup`
2. **Test in staging**: Deploy to staging environment first
3. **Monitor health checks**: Set up alerts for failed health checks
4. **Keep old images**: Maintain last 3 versions for quick rollback
5. **Document changes**: Update this README with configuration changes

### Deployment Workflow

Recommended production deployment workflow:

```bash
# 1. Run database migrations with backup
./migrate.sh --backup

# 2. Wait for migration completion
# Check logs to ensure success

# 3. Deploy application with zero downtime
./deploy.sh

# 4. Monitor deployment
docker compose ps
docker compose logs -f

# 5. Verify application functionality
# Test critical user flows
# Check error rates in logs

# 6. If issues arise, rollback
./deploy.sh --rollback  # If implemented
# or restore from backup
```

## Advanced Configuration

### Adding SSL/TLS

1. Add SSL certificates to `nginx/ssl/`:
   ```
   nginx/ssl/
   ├── cert.pem
   └── key.pem
   ```

2. Update Nginx configuration:
   ```nginx
   server {
       listen 443 ssl http2;
       ssl_certificate /etc/nginx/ssl/cert.pem;
       ssl_certificate_key /etc/nginx/ssl/key.pem;
       # ... rest of config
   }
   ```

3. Mount SSL directory in docker-compose.yml:
   ```yaml
   nginx:
     volumes:
       - ./nginx/ssl:/etc/nginx/ssl:ro
   ```

### Custom Domain Configuration

Update Nginx server blocks to match your domains:

```nginx
# nginx/conf.d/backend.conf
server_name api.yourdomain.com;

# nginx/conf.d/admin.conf
server_name admin.yourdomain.com;

# nginx/conf.d/worker.conf
server_name worker.yourdomain.com;
```

### Monitoring Integration

Add monitoring services to `docker-compose.yml`:

```yaml
prometheus:
  image: prom/prometheus
  volumes:
    - ./prometheus.yml:/etc/prometheus/prometheus.yml
  ports:
    - "9090:9090"

grafana:
  image: grafana/grafana
  ports:
    - "3000:3000"
```

## Support and Contributing

For issues or questions:
1. Check the [Troubleshooting](#troubleshooting) section
2. Review logs: `docker compose logs`
3. Open an issue in the repository

## License

[Your License Here]

---

**Last Updated**: 2024
**Maintained By**: Your Team
