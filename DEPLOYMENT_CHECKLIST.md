# Deployment Checklist

Use this checklist to ensure safe and successful deployments.

## Pre-Deployment

### Code Review
- [ ] All code changes reviewed and approved
- [ ] Unit tests passing
- [ ] Integration tests passing
- [ ] No known critical bugs

### Environment Check
- [ ] Environment variables updated in `.env` (if needed)
- [ ] Database connection tested
- [ ] Redis connection tested
- [ ] External API credentials verified

### Database
- [ ] Database migrations tested in staging
- [ ] Migration scripts reviewed
- [ ] Backward compatibility verified
- [ ] Rollback plan prepared

### Infrastructure
- [ ] Sufficient disk space available (`df -h`)
- [ ] Sufficient memory available (`free -h`)
- [ ] Docker daemon running properly
- [ ] Network connectivity verified

## Deployment Process

### Step 1: Backup
- [ ] Create database backup: `./migrate.sh --backup`
- [ ] Verify backup file created in `backups/db/`
- [ ] Note backup filename for recovery

### Step 2: Database Migrations
- [ ] Preview migrations: `./migrate.sh --dry-run`
- [ ] Run migrations: `./migrate.sh --backup`
- [ ] Verify migration success in logs
- [ ] Test database connectivity

### Step 3: Application Deployment
- [ ] Start deployment: `./deploy.sh`
- [ ] Monitor deployment progress
- [ ] Watch for errors in output
- [ ] Wait for health checks to pass

### Step 4: Verification
- [ ] Check service status: `docker compose ps`
- [ ] Verify all services are "healthy"
- [ ] Check application logs: `docker compose logs -f`
- [ ] Test critical user flows

### Step 5: Monitoring
- [ ] Monitor error rates
- [ ] Check response times
- [ ] Verify no database connection errors
- [ ] Monitor resource usage: `docker stats`

## Post-Deployment

### Immediate (0-15 minutes)
- [ ] All services running and healthy
- [ ] No error spikes in logs
- [ ] Critical features working
- [ ] User authentication working
- [ ] Database queries executing normally

### Short-term (15-60 minutes)
- [ ] Performance metrics stable
- [ ] No memory leaks detected
- [ ] No connection pool exhaustion
- [ ] Background jobs processing
- [ ] File uploads working

### Mid-term (1-24 hours)
- [ ] No gradual performance degradation
- [ ] Error rates normal
- [ ] Database connections stable
- [ ] Disk space not growing abnormally
- [ ] User reports reviewed

## Rollback Procedure

### If Issues Detected

1. **Stop Deployment** (if in progress)
   ```bash
   Ctrl+C  # Stop deploy.sh script
   ```

2. **Assess Severity**
   - Critical: Immediate rollback required
   - High: Rollback within 5 minutes
   - Medium: Fix forward or rollback
   - Low: Monitor and fix forward

3. **Execute Rollback**
   ```bash
   # Rollback application
   docker compose down
   docker compose up -d

   # Rollback database (if needed)
   ./migrate.sh --rollback --backup
   ```

4. **Verify Rollback**
   - [ ] Services running on old version
   - [ ] Application functioning normally
   - [ ] Database restored (if needed)
   - [ ] Users can access application

5. **Post-Mortem**
   - [ ] Document what went wrong
   - [ ] Identify root cause
   - [ ] Create fix plan
   - [ ] Update tests to catch issue
   - [ ] Schedule re-deployment

## Emergency Contacts

- **DevOps Team**: [contact info]
- **Database Admin**: [contact info]
- **On-call Engineer**: [contact info]
- **Team Lead**: [contact info]

## Common Issues and Solutions

### Deployment Fails

**Symptom**: deploy.sh exits with error

**Actions**:
1. Check error message in output
2. Review logs: `docker compose logs --tail=100`
3. Verify environment variables
4. Check disk space
5. Rollback if needed

### Health Checks Fail

**Symptom**: Services show as unhealthy

**Actions**:
1. Check health endpoint: `curl http://localhost:7007/health`
2. Increase start_period in docker-compose.yml
3. Review application startup logs
4. Check database connectivity
5. Verify Redis connectivity

### High Memory Usage

**Symptom**: Containers using too much memory

**Actions**:
1. Check with `docker stats`
2. Review for memory leaks
3. Restart affected services
4. Scale up resources if needed
5. Investigate root cause

### Database Connection Errors

**Symptom**: Can't connect to database

**Actions**:
1. Verify database is running
2. Check credentials in .env
3. Test connection manually
4. Check network connectivity
5. Review database logs

## Notes

- Always deploy during low-traffic periods if possible
- Have at least two team members available during deployment
- Keep communication channels open
- Document any deviations from this checklist
- Update this checklist based on lessons learned

---

**Last Updated**: [Date]
**Next Review**: [Date]
