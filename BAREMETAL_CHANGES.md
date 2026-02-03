# Bare-Metal Installation Changes

## Summary

All documentation and scripts have been updated to reflect a bare-metal installation instead of Docker deployment. The system now uses systemd services and direct system paths.

## Changes Made

### 1. DEPLOYMENT_GUIDE.md

**Updated sections:**
- **Software Requirements**: Replaced Docker/Docker Compose with PostgreSQL, Keycloak, Synapse, Nginx, systemd
- **Initial Setup**: Added installation instructions for bare-metal packages
  - PostgreSQL installation (Ubuntu/Debian and RHEL/CentOS)
  - Keycloak installation from tarball
  - Synapse installation (package or from source)
- **Service Deployment**: Updated to use systemd commands instead of docker-compose
  - `systemctl status` instead of `docker-compose ps`
  - `journalctl` instead of `docker-compose logs`
- **Emergency Mode Activation**: Updated Nginx reload command
- **Backup and Recovery**: Updated backup paths and restore procedures
- **Troubleshooting**: All sections updated for bare-metal commands
- **Security Hardening**: Updated package update commands

### 2. scripts/deploy.sh

**Complete rewrite for bare-metal:**
- Removed Docker checks
- Added checks for PostgreSQL, Synapse, Keycloak, Nginx
- Configures PostgreSQL databases using `sudo -u postgres psql`
- Copies configuration files to system paths:
  - `/etc/matrix-synapse/`
  - `/opt/keycloak/conf/`
  - `/etc/nginx/sites-available/`
- Copies SSL certificates to `/etc/ssl/`
- Creates systemd services
- Uses `systemctl start/enable` instead of `docker-compose up`

### 3. scripts/health-check.sh

**Updated service checks:**
- Uses `systemctl is-active` instead of `docker-compose ps`
- Uses `sudo -u postgres pg_isready` for PostgreSQL
- Uses `journalctl` for log checking
- Checks system paths for certificates
- Adds database connection tests

### 4. scripts/backup.sh

**Updated backup paths:**
- PostgreSQL: `sudo -u postgres pg_dump`
- Synapse data: `/var/lib/matrix-synapse/`
- Synapse config: `/etc/matrix-synapse/`
- Keycloak: `/opt/keycloak/`
- Nginx: `/etc/nginx/`
- SSL certificates: `/etc/ssl/`
- Uses `tar` instead of `docker run` for volume backups

### 5. scripts/test-emergency-mode.sh

**Updated test commands:**
- Uses `systemctl is-active` for service status
- Uses `journalctl` for log checking
- Uses `sudo nginx -t` for configuration testing
- Tests database connections with `psql`
- All health checks adapted for bare-metal

## System Paths Used

### Directories
- `/etc/matrix-synapse/` - Synapse configuration
- `/var/lib/matrix-synapse/` - Synapse data
- `/opt/keycloak/` - Keycloak installation
- `/etc/nginx/sites-available/` - Nginx configuration
- `/etc/ssl/certs/` - SSL certificates
- `/etc/ssl/private/` - SSL private keys

### Systemd Services
- `postgresql` - PostgreSQL database
- `matrix-synapse` - Synapse Matrix homeserver
- `keycloak` - Keycloak authentication server
- `nginx` - Nginx reverse proxy

## Commands Reference

### Service Management
```bash
# Check status
sudo systemctl status <service>

# Start service
sudo systemctl start <service>

# Stop service
sudo systemctl stop <service>

# Restart service
sudo systemctl restart <service>

# Enable on boot
sudo systemctl enable <service>
```

### Log Management
```bash
# View logs
sudo journalctl -u <service> -f

# View recent logs
sudo journalctl -u <service> --since "1 hour ago"

# Nginx logs
sudo tail -f /var/log/nginx/access.log
sudo tail -f /var/log/nginx/error.log
```

### Database Management
```bash
# Connect to PostgreSQL
sudo -u postgres psql

# Backup database
sudo -u postgres pg_dump -U <user> <database> > backup.sql

# Restore database
sudo -u postgres psql -U <user> <database> < backup.sql
```

### Configuration Testing
```bash
# Test Nginx configuration
sudo nginx -t

# Reload Nginx
sudo systemctl reload nginx
```

## Prerequisites for Deployment

Before running `./scripts/deploy.sh`, ensure:

1. **PostgreSQL** is installed and running
2. **Synapse** is installed (package or from source)
3. **Keycloak** is installed in `/opt/keycloak/`
4. **Nginx** is installed and running
5. User has **sudo** access
6. `.env` file is configured with passwords

## Migration from Docker

If migrating from Docker deployment:

1. Export data from Docker volumes
2. Install bare-metal packages
3. Import data to system paths
4. Update configuration files
5. Run `./scripts/deploy.sh`
6. Test with `./scripts/test-emergency-mode.sh`

## Support

For issues:
- Check service logs: `sudo journalctl -u <service>`
- Run health check: `./scripts/health-check.sh`
- Run test suite: `./scripts/test-emergency-mode.sh`
- Review troubleshooting section in DEPLOYMENT_GUIDE.md
