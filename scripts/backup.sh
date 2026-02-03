#!/bin/bash
#
# Backup Emergency Matrix System (Bare-Metal)
# Usage: ./backup.sh [backup_directory]
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
BACKUP_DIR="${1:-${PROJECT_DIR}/backups/$(date +%Y%m%d-%H%M%S)}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Emergency Matrix Backup (Bare-Metal) ===${NC}"
echo ""

# Create backup directory
mkdir -p "${BACKUP_DIR}"
echo -e "${BLUE}Backup directory: ${BACKUP_DIR}${NC}"
echo ""

# Check if services are running
if ! systemctl is-active --quiet postgresql; then
    echo -e "${YELLOW}Warning: PostgreSQL is not running. Skipping database backup.${NC}"
    BACKUP_DB_ONLY=true
else
    BACKUP_DB_ONLY=false
fi

# Backup PostgreSQL databases
echo -e "${BLUE}Backing up PostgreSQL databases...${NC}"
if [ "$BACKUP_DB_ONLY" = false ]; then
    # Backup Synapse database
    sudo -u postgres pg_dump -U synapse synapse > "${BACKUP_DIR}/synapse-db.sql"
    echo -e "${GREEN}✓ Synapse database backed up${NC}"

    # Backup Keycloak database
    sudo -u postgres pg_dump -U keycloak keycloak > "${BACKUP_DIR}/keycloak-db.sql"
    echo -e "${GREEN}✓ Keycloak database backed up${NC}"
else
    echo -e "${YELLOW}⊘ Database backups skipped (PostgreSQL not running)${NC}"
fi

# Backup Synapse data
echo -e "${BLUE}Backing up Synapse data...${NC}"
if [ -d "/var/lib/matrix-synapse" ]; then
    sudo tar czf "${BACKUP_DIR}/synapse-data.tar.gz" -C /var/lib matrix-synapse/
    echo -e "${GREEN}✓ Synapse data backed up${NC}"
else
    echo -e "${YELLOW}⊘ Synapse data directory not found${NC}"
fi

# Backup Synapse configuration
echo -e "${BLUE}Backing up Synapse configuration...${NC}"
if [ -d "/etc/matrix-synapse" ]; then
    sudo tar czf "${BACKUP_DIR}/synapse-config.tar.gz" -C /etc matrix-synapse/
    echo -e "${GREEN}✓ Synapse configuration backed up${NC}"
else
    echo -e "${YELLOW}⊘ Synapse configuration directory not found${NC}"
fi

# Backup Keycloak data
echo -e "${BLUE}Backing up Keycloak data...${NC}"
if [ -d "/opt/keycloak" ]; then
    sudo tar czf "${BACKUP_DIR}/keycloak-data.tar.gz" -C /opt keycloak/
    echo -e "${GREEN}✓ Keycloak data backed up${NC}"
else
    echo -e "${YELLOW}⊘ Keycloak directory not found${NC}"
fi

# Backup Nginx configuration
echo -e "${BLUE}Backing up Nginx configuration...${NC}"
if [ -d "/etc/nginx" ]; then
    sudo tar czf "${BACKUP_DIR}/nginx-config.tar.gz" -C /etc nginx/
    echo -e "${GREEN}✓ Nginx configuration backed up${NC}"
else
    echo -e "${YELLOW}⊘ Nginx configuration directory not found${NC}"
fi

# Backup certificates
echo -e "${BLUE}Backing up certificates...${NC}"
if [ -d "${PROJECT_DIR}/certs" ]; then
    tar czf "${BACKUP_DIR}/certificates.tar.gz" -C "${PROJECT_DIR}" certs/
    echo -e "${GREEN}✓ Certificates backed up${NC}"
else
    echo -e "${YELLOW}⊘ Certificates directory not found${NC}"
fi

# Backup SSL certificates from system
echo -e "${BLUE}Backing up SSL certificates...${NC}"
mkdir -p "${BACKUP_DIR}/ssl"
if [ -f "/etc/ssl/certs/matrix-emergency.crt" ]; then
    sudo cp /etc/ssl/certs/matrix-emergency.crt "${BACKUP_DIR}/ssl/"
fi
if [ -f "/etc/ssl/private/matrix-emergency.key" ]; then
    sudo cp /etc/ssl/private/matrix-emergency.key "${BACKUP_DIR}/ssl/"
fi
if [ -f "/etc/ssl/certs/keycloak-emergency.crt" ]; then
    sudo cp /etc/ssl/certs/keycloak-emergency.crt "${BACKUP_DIR}/ssl/"
fi
if [ -f "/etc/ssl/private/keycloak-emergency.key" ]; then
    sudo cp /etc/ssl/private/keycloak-emergency.key "${BACKUP_DIR}/ssl/"
fi
if [ -f "/etc/ssl/certs/emergency-ca.crt" ]; then
    sudo cp /etc/ssl/certs/emergency-ca.crt "${BACKUP_DIR}/ssl/"
fi
tar czf "${BACKUP_DIR}/ssl-certificates.tar.gz" -C "${BACKUP_DIR}" ssl/
rm -rf "${BACKUP_DIR}/ssl"
echo -e "${GREEN}✓ SSL certificates backed up${NC}"

# Backup configuration files
echo -e "${BLUE}Backing up configuration files...${NC}"
tar czf "${BACKUP_DIR}/config.tar.gz" \
    -C "${PROJECT_DIR}" \
    configuration/ \
    .env.example \
    scripts/

# Backup environment file (without sensitive data)
echo -e "${BLUE}Creating environment template...${NC}"
grep -v "PASSWORD\|SECRET\|KEY" "${PROJECT_DIR}/.env" > "${BACKUP_DIR}/env-template.txt" 2>/dev/null || true
echo -e "${GREEN}✓ Environment template created${NC}"

# Create backup manifest
echo -e "${BLUE}Creating backup manifest...${NC}"
cat > "${BACKUP_DIR}/MANIFEST.txt" << EOF
Emergency Matrix Backup Manifest
===============================
Backup Date: $(date)
Backup Directory: ${BACKUP_DIR}
Backup Type: $([ "$BACKUP_DB_ONLY" = true ] && echo "Configuration Only" || echo "Full Backup")

Files Included:
$(ls -lh "${BACKUP_DIR}")

System Information:
- OS: $(uname -s) $(uname -r)
- Hostname: $(hostname)
- PostgreSQL Version: $(sudo -u postgres psql --version)
- Synapse Version: $(synctl --version 2>/dev/null || echo "Not found")
- Keycloak Version: $(/opt/keycloak/bin/kc.sh --version 2>/dev/null | head -1 || echo "Not found")
- Nginx Version: $(nginx -v 2>&1)

Backup Size: $(du -sh "${BACKUP_DIR}" | cut -f1)

Notes:
- CA private key is included in certificates.tar.gz
- Store this backup securely
- Keep multiple backup copies in different locations
- Test restore procedures regularly
EOF
echo -e "${GREEN}✓ Backup manifest created${NC}"

# Compress backup
echo -e "${BLUE}Compressing backup...${NC}"
cd "$(dirname "${BACKUP_DIR}")"
tar czf "$(basename "${BACKUP_DIR}").tar.gz" "$(basename "${BACKUP_DIR}")"
rm -rf "$(basename "${BACKUP_DIR}")"
BACKUP_FILE="$(pwd)/$(basename "${BACKUP_DIR}").tar.gz"

# Set proper permissions
chmod 600 "${BACKUP_FILE}"

# Display summary
echo ""
echo -e "${GREEN}=== Backup Complete ===${NC}"
echo ""
echo "Backup file: ${BACKUP_FILE}"
echo "Backup size: $(du -h "${BACKUP_FILE}" | cut -f1)"
echo ""
echo -e "${YELLOW}Contents:${NC}"
tar -tzf "${BACKUP_FILE}"
echo ""
echo -e "${RED}IMPORTANT SECURITY NOTES:${NC}"
echo "1. Store the backup file in a secure, encrypted location"
echo "2. Keep multiple backup copies in different physical locations"
echo "3. Test restore procedures regularly"
echo "4. The backup contains sensitive data (CA private key, database)"
echo "5. Never share the backup file via unencrypted channels"
echo ""
echo -e "${GREEN}To restore from backup:${NC}"
echo "  tar xzf ${BACKUP_FILE}"
echo "  ./scripts/restore.sh $(basename "${BACKUP_DIR}")"
echo ""