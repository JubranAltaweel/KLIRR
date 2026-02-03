# Emergency Matrix Deployment Guide

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Initial Setup](#initial-setup)
3. [Certificate Authority Setup](#certificate-authority-setup)
4. [Client Certificate Generation](#client-certificate-generation)
5. [Service Deployment](#service-deployment)
6. [Keycloak Configuration](#keycloak-configuration)
7. [Emergency Mode Activation](#emergency-mode-activation)
8. [Testing](#testing)
9. [Backup and Recovery](#backup-and-recovery)
10. [Troubleshooting](#troubleshooting)

## Prerequisites

### Hardware Requirements
- **Minimum**: 4 CPU cores, 8 GB RAM, 50 GB SSD
- **Recommended**: 8 CPU cores, 16 GB RAM, 100 GB SSD

### Software Requirements
- PostgreSQL 15+
- Keycloak 23+ (WildFly or Quarkus distribution)
- Synapse (Matrix.org homeserver)
- Nginx 1.24+
- OpenSSL 3.0+
- systemd (for service management)
- Bash 4.0+
- curl, wget, jq

### Network Requirements
- Internal DNS configured for:
  - `matrix.emergency.local` → Synapse server
  - `keycloak.emergency.local` → Keycloak server
- Firewall ports:
  - 80 (HTTP)
  - 443 (HTTPS)
  - 8008 (Synapse API - internal)
  - 8080 (Keycloak - internal)

## Initial Setup

### 1. Clone or Create Project Directory

```bash
mkdir -p emergency-matrix
cd emergency-matrix
```

### 2. Install Required Packages

**Ubuntu/Debian:**
```bash
sudo apt update
sudo apt install -y postgresql postgresql-contrib nginx openssl curl wget jq
```

**RHEL/CentOS:**
```bash
sudo dnf install -y postgresql-server postgresql-contrib nginx openssl curl wget jq
sudo postgresql-setup initdb
sudo systemctl enable --now postgresql
```

### 3. Install Keycloak

Download and install Keycloak:
```bash
cd /opt
sudo wget https://github.com/keycloak/keycloak/releases/download/23.0.6/keycloak-23.0.6.tar.gz
sudo tar xzf keycloak-23.0.6.tar.gz
sudo mv keycloak-23.0.6 keycloak
sudo rm keycloak-23.0.6.tar.gz

# Create keycloak user
sudo useradd -r -d /opt/keycloak -s /sbin/nologin keycloak
sudo chown -R keycloak:keycloak /opt/keycloak
```

### 4. Install Synapse

**Ubuntu/Debian:**
```bash
sudo apt install -y matrix-synapse
```

**From source (recommended):**
```bash
sudo apt install -y python3-venv python3-pip libpq-dev
sudo mkdir -p /etc/matrix-synapse /var/lib/matrix-synapse
sudo useradd -r -d /var/lib/matrix-synapse -s /sbin/nologin matrix-synapse
sudo chown -R matrix-synapse:matrix-synapse /etc/matrix-synapse /var/lib/matrix-synapse
```

### 5. Configure Environment Variables

```bash
cp .env.example .env
nano .env
```

**Critical passwords to change:**
- `POSTGRES_PASSWORD`
- `KEYCLOAK_ADMIN_PASSWORD`
- `KEYCLOAK_DB_PASSWORD`
- `CA_PASSWORD` (set during CA setup)

### 6. Make Scripts Executable

```bash
chmod +x scripts/*.sh
```

## Certificate Authority Setup

### 1. Generate CA

```bash
./scripts/setup-ca.sh
```

You will be prompted for:
- Country code (default: SE)
- State/Province (default: Stockholm)
- Organization (default: Emergency Communications)
- Common Name (default: Emergency Matrix CA)
- CA private key password

### 2. Secure CA Private Key

```bash
# The CA private key is at: certs/ca/private/ca.key
# Store this offline in a secure location
chmod 600 certs/ca/private/ca.key

# Backup CA certificate and key
tar -czf ca-backup-$(date +%Y%m%d).tar.gz certs/ca/
# Store backup in multiple secure locations
```

### 3. Distribute CA Certificate

Copy `certs/ca.crt` to all client devices that will connect to the system.

## Client Certificate Generation

### 1. Generate Admin Certificate

```bash
./scripts/generate-client-cert.sh admin admin@emergency.local IT
```

You will be prompted for:
- PKCS#12 export password
- This password will be needed to import the certificate

### 2. Generate User Certificates

```bash
./scripts/generate-client-cert.sh john.doe john.doe@emergency.local Operations
./scripts/generate-client-cert.sh jane.smith jane.smith@emergency.local Communications
```

### 3. Distribute Certificates

Each user receives:
- `<username>.p12` - PKCS#12 bundle (import this)
- CA certificate (`certs/ca.crt`)

**Distribution methods:**
- Secure file transfer
- Encrypted email
- USB drive (hand-delivered)
- Mobile device management (MDM)

### 4. Import Certificates on Client Devices

**Windows:**
```powershell
# Double-click the .p12 file
# Follow the import wizard
# Store in: Personal
# Enter the PKCS#12 password
```

**macOS:**
```bash
# Double-click the .p12 file
# Add to Keychain: System
# Enter the PKCS#12 password
# Set trust: Always Trust
```

**Linux:**
```bash
# Extract from PKCS#12
openssl pkcs12 -in username.p12 -out client-cert.pem -clcerts -nokeys
openssl pkcs12 -in username.p12 -out client-key.pem -nocerts -nodes

# Import to system trust store
sudo cp client-cert.pem /usr/local/share/ca-certificates/
sudo update-ca-certificates
```

**Mobile (iOS/Android):**
- Send .p12 file via secure channel
- Open file on device
- Install in Settings/Security/Credentials
- Enter PKCS#12 password

## Service Deployment

### 1. Deploy All Services

```bash
./scripts/deploy.sh
```

This script will:
- Verify environment configuration
- Set up CA if not exists
- Generate admin certificate if none exists
- Configure PostgreSQL databases
- Install and configure systemd services
- Start all services (PostgreSQL, Synapse, Keycloak, Nginx)
- Wait for services to be healthy
- Display deployment summary

### 2. Verify Services are Running

```bash
sudo systemctl status postgresql
sudo systemctl status matrix-synapse
sudo systemctl status keycloak
sudo systemctl status nginx
```

Expected output:
```
● postgresql.service - PostgreSQL database server
   Loaded: loaded (/usr/lib/systemd/system/postgresql.service; enabled)
   Active: active (running)

● matrix-synapse.service - Synapse Matrix homeserver
   Loaded: loaded (/etc/systemd/system/matrix-synapse.service; enabled)
   Active: active (running)

● keycloak.service - Keycloak Server
   Loaded: loaded (/etc/systemd/system/keycloak.service; enabled)
   Active: active (running)

● nginx.service - A high performance web server
   Loaded: loaded (/usr/lib/systemd/system/nginx.service; enabled)
   Active: active (running)
```

### 3. Check Logs

```bash
# Synapse logs
sudo journalctl -u matrix-synapse -f

# Keycloak logs
sudo journalctl -u keycloak -f

# Nginx logs
sudo tail -f /var/log/nginx/access.log
sudo tail -f /var/log/nginx/error.log

# PostgreSQL logs
sudo tail -f /var/log/postgresql/postgresql-*.log
```

## Keycloak Configuration

### 1. Access Keycloak Admin Console

Navigate to: https://keycloak.emergency.local/admin/

Login with:
- Username: `admin` (or from .env)
- Password: (from .env file)

### 2. Import Realm Configuration

1. Go to **Realm Settings** → **Import**
2. Upload `keycloak/realm-export.json`
3. Click **Import**

### 3. Configure X.509 Certificate Authentication

#### Step 3.1: Add X.509 Authentication Flow

1. Go to **Realm Settings** → **Authentication**
2. Click **Flows** tab
3. Create new flow: `x509-browser`
4. Type: `browser`
5. Add execution: `X509/Validate Username Form`
6. Add execution: `X509/Validate Username`

#### Step 3.2: Configure X.509 Authenticator

1. Go to **Authentication** → **X509/Validate Username**
2. Click **Config**
3. Settings:
   ```
   X.509 Certificate User Mapper: Subject's Common Name
   Regular Expression: (.*)
   Time Period: 3600
   ```
4. Save

#### Step 3.3: Enable X.509 for Browser Flow

1. Go to **Authentication** → **Browser**
2. Add execution: `X509/Validate Username Form`
3. Set requirement to `ALTERNATIVE`
4. Save

### 4. Configure Synapse OIDC Client

1. Go to **Clients** → **synapse**
2. Verify settings:
   - Client ID: `synapse`
   - Client Secret: (from .env)
   - Valid Redirect URIs: `https://matrix.emergency.local/*`
   - Web Origins: `https://matrix.emergency.local`

### 5. Create Users

1. Go to **Users** → **Add user**
2. Enter username
3. Set email
4. Set credentials (for normal mode)
5. Assign roles

### 6. Test Authentication

1. Open browser: https://matrix.emergency.local
2. You should be redirected to Keycloak
3. Login with username/password
4. Verify successful authentication

## Emergency Mode Activation

### Scenario: Active Directory is Down

### Step 1: Activate Certificate Authentication in Keycloak

1. Access Keycloak Admin Console
2. Go to **Authentication** → **Browser**
3. Change `X509/Validate Username Form` requirement to `REQUIRED`
4. Save

### Step 2: Configure Nginx for Certificate-Only Mode

Edit `/etc/nginx/sites-available/matrix-emergency`:

```nginx
# Change this line:
ssl_verify_client optional;

# To:
ssl_verify_client on;
```

Reload Nginx:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

### Step 3: Notify Users

Send emergency notification:
- "AD is down. Use certificate authentication."
- "Ensure your client certificate is installed."
- "Access Matrix at https://matrix.emergency.local"

### Step 4: Verify Emergency Mode

```bash
./scripts/test-emergency-mode.sh
```

### Step 5: Monitor System

```bash
# Watch authentication logs
sudo journalctl -u keycloak -f | grep -i "x509\|certificate"

# Watch Matrix access logs
sudo journalctl -u matrix-synapse -f | grep -i "auth\|login"

# Watch Nginx access logs
sudo tail -f /var/log/nginx/access.log | grep -i "certificate"
```

## Testing

### 1. Run Full Test Suite

```bash
./scripts/test-emergency-mode.sh
```

### 2. Test Certificate Authentication

```bash
# Test with curl
curl -v --cert certs/clients/admin/admin.crt \
        --key certs/clients/admin/admin.key \
        https://matrix.emergency.local/_matrix/client/versions
```

### 3. Test Matrix Client

1. Install Element Web or Element Desktop
2. Configure homeserver: `https://matrix.emergency.local`
3. Login via Keycloak
4. Create/join rooms
5. Send messages
6. Verify receipt

### 4. Test Emergency Mode

1. Simulate AD failure (stop LDAP federation)
2. Activate certificate authentication
3. Login with client certificate
4. Verify successful authentication
5. Test communication

## Backup and Recovery

### 1. Automated Backup Script

Use the provided `scripts/backup.sh`:

```bash
./scripts/backup.sh
```

This script will:
- Backup PostgreSQL databases
- Backup Synapse data directories
- Backup Keycloak data directories
- Backup certificates
- Backup configuration files
- Create a compressed backup archive

### 2. Schedule Backups

Add to crontab:

```bash
# Daily backup at 2 AM
0 2 * * * /path/to/emergency-matrix/scripts/backup.sh
```

### 3. Restore from Backup

```bash
# Stop services
sudo systemctl stop matrix-synapse keycloak nginx

# Extract backup
tar xzf /backups/emergency-matrix/20260203-020000.tar.gz -C /tmp

# Restore PostgreSQL
sudo -u postgres psql synapse < /tmp/20260203-020000/synapse-db.sql

# Restore Synapse data
sudo tar xzf /tmp/20260203-020000/synapse-data.tar.gz -C /var/lib/matrix-synapse

# Restore Keycloak data
sudo tar xzf /tmp/20260203-020000/keycloak-data.tar.gz -C /opt/keycloak

# Restore certificates
sudo tar xzf /tmp/20260203-020000/certificates.tar.gz -C /etc

# Start services
sudo systemctl start postgresql matrix-synapse keycloak nginx
```

## Troubleshooting

### Issue: Services Won't Start

**Symptoms:** Systemd services fail to start

**Solutions:**
```bash
# Check service status
sudo systemctl status postgresql
sudo systemctl status matrix-synapse
sudo systemctl status keycloak
sudo systemctl status nginx

# Check logs
sudo journalctl -xe
sudo journalctl -u matrix-synapse -n 50
sudo journalctl -u keycloak -n 50

# Check port conflicts
sudo ss -tulpn | grep -E '80|443|8008|8080'

# Check disk space
df -h

# Restart services
sudo systemctl restart postgresql matrix-synapse keycloak nginx
```

### Issue: Certificate Authentication Fails

**Symptoms:** Clients cannot authenticate with certificates

**Solutions:**
```bash
# Verify CA certificate
openssl x509 -in /etc/ssl/certs/emergency-ca.crt -text -noout

# Verify client certificate
openssl x509 -in certs/clients/username/username.crt -text -noout

# Verify certificate chain
openssl verify -CAfile /etc/ssl/certs/emergency-ca.crt certs/clients/username/username.crt

# Check CRL
openssl crl -in /etc/ssl/certs/emergency-ca.crl -text -noout

# Check Nginx configuration
sudo nginx -t

# Reload Nginx
sudo systemctl reload nginx

# Check Nginx error logs
sudo tail -f /var/log/nginx/error.log
```

### Issue: Synapse Cannot Connect to Keycloak

**Symptoms:** OIDC authentication fails

**Solutions:**
```bash
# Check Keycloak is running
sudo systemctl status keycloak
curl http://localhost:8080/health/ready

# Check Synapse logs
sudo journalctl -u matrix-synapse -f | grep -i "oidc\|keycloak"

# Verify OIDC configuration in homeserver.yaml
sudo cat /etc/matrix-synapse/homeserver.yaml | grep -A 20 "oidc_config"

# Test Keycloak endpoint
curl http://localhost:8080/realms/emergency/.well-known/openid-configuration
```

### Issue: Database Connection Errors

**Symptoms:** Services cannot connect to PostgreSQL

**Solutions:**
```bash
# Check PostgreSQL is running
sudo systemctl status postgresql

# Test PostgreSQL connection
sudo -u postgres pg_isready

# Check PostgreSQL logs
sudo tail -f /var/log/postgresql/postgresql-*.log

# Verify database exists
sudo -u postgres psql -l

# Test connection as synapse user
sudo -u postgres psql -U synapse -d synapse -c "SELECT 1;"
```

### Issue: High Memory Usage

**Symptoms:** System runs out of memory

**Solutions:**
```bash
# Check memory usage
free -h
top

# Check service memory usage
systemctl show matrix-synapse -p MemoryCurrent
systemctl show keycloak -p MemoryCurrent

# Configure memory limits in systemd service files
# Edit /etc/systemd/system/matrix-synapse.service
[Service]
MemoryLimit=2G
MemorySwapMax=2G

# Reload systemd and restart
sudo systemctl daemon-reload
sudo systemctl restart matrix-synapse keycloak
```

### Issue: Cannot Access from External Network

**Symptoms:** Services only accessible locally

**Solutions:**
```bash
# Check firewall
sudo ufw status
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# Check Nginx binding
sudo ss -tulpn | grep nginx

# Verify DNS resolution
nslookup matrix.emergency.local

# Check Nginx configuration
sudo nginx -t
sudo systemctl status nginx
```

## Security Hardening

### 1. Change All Default Passwords

```bash
# Generate strong passwords
openssl rand -base64 32

# Update .env file
nano .env
```

### 2. Enable Firewall

```bash
# Ubuntu/Debian
sudo ufw enable
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw deny 8008/tcp  # Synapse API - internal only
sudo ufw deny 8080/tcp  # Keycloak - internal only

# CentOS/RHEL
sudo firewall-cmd --permanent --add-service=http
sudo firewall-cmd --permanent --add-service=https
sudo firewall-cmd --reload
```

### 3. Enable SELinux (if using RHEL/CentOS)

```bash
sudo setenforce 1
```

### 4. Regular Security Audits

```bash
# Check for vulnerabilities in installed packages
sudo apt list --upgradable  # Ubuntu/Debian
sudo dnf check-update        # RHEL/CentOS

# Update packages regularly
sudo apt update && sudo apt upgrade -y  # Ubuntu/Debian
sudo dnf upgrade -y                    # RHEL/CentOS

# Check Synapse version
synctl --version

# Check Keycloak version
/opt/keycloak/bin/kc.sh --version
```

### 5. Monitor Logs

```bash
# Set up log aggregation
# Send logs to SIEM (e.g., ELK, Splunk)

# Monitor for suspicious activity
sudo journalctl -f | grep -i "failed\|error\|attack"
sudo tail -f /var/log/nginx/access.log | grep -i "failed\|error\|attack"
```

## Maintenance

### Daily Tasks
- [ ] Check service health
- [ ] Review error logs
- [ ] Monitor disk space

### Weekly Tasks
- [ ] Review authentication logs
- [ ] Check certificate expirations
- [ ] Verify backups completed

### Monthly Tasks
- [ ] Rotate certificates
- [ ] Review access logs
- [ ] Update system packages
- [ ] Test emergency procedures

### Quarterly Tasks
- [ ] Security audit
- [ ] Disaster recovery test
- [ ] Performance review
- [ ] Update documentation

## Support

For issues or questions:
1. Check logs: `sudo journalctl -u matrix-synapse -u keycloak -u nginx`
2. Run test script: `./scripts/test-emergency-mode.sh`
3. Review troubleshooting section
4. Check official documentation:
   - [Matrix.org](https://matrix.org/docs/)
   - [Keycloak](https://www.keycloak.org/documentation)
   - [Synapse](https://matrix-org.github.io/synapse/latest/)

---

**Last Updated:** 2026-02-03
**Version:** 1.0.0