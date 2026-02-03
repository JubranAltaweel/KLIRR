#!/bin/bash
#
# Deploy Emergency Matrix System (Bare-Metal Installation)
# This script handles the complete deployment process for bare-metal servers
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Emergency Matrix Deployment (Bare-Metal) ===${NC}"
echo ""

# Check if running as root
if [ "$EUID" -eq 0 ]; then
    echo -e "${RED}Please do not run this script as root. Use sudo for privileged operations.${NC}"
    exit 1
fi

# Check if .env exists
if [ ! -f "${PROJECT_DIR}/.env" ]; then
    echo -e "${YELLOW}Creating .env file from .env.example...${NC}"
    cp "${PROJECT_DIR}/.env.example" "${PROJECT_DIR}/.env"
    echo -e "${YELLOW}Please edit ${PROJECT_DIR}/.env and update the passwords before continuing.${NC}"
    echo ""
    read -p "Press Enter after you have updated the .env file..."
fi

# Source environment variables
source "${PROJECT_DIR}/.env"

# Check if CA exists
if [ ! -f "${PROJECT_DIR}/certs/ca/certs/ca.crt" ]; then
    echo -e "${YELLOW}CA not found. Setting up CA...${NC}"
    bash "${SCRIPT_DIR}/setup-ca.sh"
    echo ""
fi

# Check if at least one client certificate exists
if [ -z "$(ls -A ${PROJECT_DIR}/certs/clients 2>/dev/null)" ]; then
    echo -e "${YELLOW}No client certificates found. Generating admin certificate...${NC}"
    read -p "Enter admin username [admin]: " ADMIN_USER
    ADMIN_USER=${ADMIN_USER:-admin}
    bash "${SCRIPT_DIR}/generate-client-cert.sh" "${ADMIN_USER}" "admin@emergency.local" "IT"
    echo ""
fi

# Check if user has sudo access
echo -e "${BLUE}Checking sudo access...${NC}"
if ! sudo -v &> /dev/null; then
    echo -e "${RED}This script requires sudo access to install and configure services.${NC}"
    exit 1
fi
echo -e "${GREEN}✓ Sudo access verified${NC}"
echo ""

# Check if PostgreSQL is installed
echo -e "${BLUE}Checking PostgreSQL installation...${NC}"
if ! command -v psql &> /dev/null; then
    echo -e "${RED}PostgreSQL is not installed. Please install PostgreSQL first.${NC}"
    echo "Ubuntu/Debian: sudo apt install postgresql postgresql-contrib"
    echo "RHEL/CentOS: sudo dnf install postgresql-server"
    exit 1
fi
echo -e "${GREEN}✓ PostgreSQL is installed${NC}"
echo ""

# Check if Synapse is installed
echo -e "${BLUE}Checking Synapse installation...${NC}"
if ! command -v synctl &> /dev/null && ! dpkg -l | grep -q matrix-synapse; then
    echo -e "${YELLOW}Synapse is not installed. Please install Synapse first.${NC}"
    echo "Ubuntu/Debian: sudo apt install matrix-synapse"
    echo "Or install from source: https://matrix-org.github.io/synapse/latest/install/installation.html"
    exit 1
fi
echo -e "${GREEN}✓ Synapse is installed${NC}"
echo ""

# Check if Keycloak is installed
echo -e "${BLUE}Checking Keycloak installation...${NC}"
if [ ! -d "/opt/keycloak" ]; then
    echo -e "${RED}Keycloak is not installed. Please install Keycloak first.${NC}"
    echo "Download from: https://www.keycloak.org/downloads"
    exit 1
fi
echo -e "${GREEN}✓ Keycloak is installed${NC}"
echo ""

# Check if Nginx is installed
echo -e "${BLUE}Checking Nginx installation...${NC}"
if ! command -v nginx &> /dev/null; then
    echo -e "${RED}Nginx is not installed. Please install Nginx first.${NC}"
    echo "Ubuntu/Debian: sudo apt install nginx"
    echo "RHEL/CentOS: sudo dnf install nginx"
    exit 1
fi
echo -e "${GREEN}✓ Nginx is installed${NC}"
echo ""

# Configure PostgreSQL
echo -e "${BLUE}Configuring PostgreSQL...${NC}"

# Create synapse user and database
sudo -u postgres psql -c "SELECT 1 FROM pg_user WHERE usename = 'synapse'" | grep -q 1 || \
    sudo -u postgres psql -c "CREATE USER synapse WITH PASSWORD '${POSTGRES_PASSWORD:-synapse}';"

sudo -u postgres psql -lqt | cut -d \| -f 1 | grep -qw synapse || \
    sudo -u postgres psql -c "CREATE DATABASE synapse OWNER synapse;"

# Create keycloak user and database
sudo -u postgres psql -c "SELECT 1 FROM pg_user WHERE usename = 'keycloak'" | grep -q 1 || \
    sudo -u postgres psql -c "CREATE USER keycloak WITH PASSWORD '${KEYCLOAK_DB_PASSWORD:-keycloak}';"

sudo -u postgres psql -lqt | cut -d \| -f 1 | grep -qw keycloak || \
    sudo -u postgres psql -c "CREATE DATABASE keycloak OWNER keycloak;"

echo -e "${GREEN}✓ PostgreSQL configured${NC}"
echo ""

# Configure Synapse
echo -e "${BLUE}Configuring Synapse...${NC}"

# Create necessary directories
sudo mkdir -p /etc/matrix-synapse
sudo mkdir -p /var/lib/matrix-synapse/media_storage
sudo chown -R matrix-synapse:matrix-synapse /etc/matrix-synapse /var/lib/matrix-synapse

# Copy configuration
if [ -f "${PROJECT_DIR}/configuration/Synapse/homeserver.yaml" ]; then
    sudo cp "${PROJECT_DIR}/configuration/Synapse/homeserver.yaml" /etc/matrix-synapse/
    sudo chown matrix-synapse:matrix-synapse /etc/matrix-synapse/homeserver.yaml
fi

if [ -f "${PROJECT_DIR}/configuration/Synapse/log.config" ]; then
    sudo cp "${PROJECT_DIR}/configuration/Synapse/log.config" /etc/matrix-synapse/
    sudo chown matrix-synapse:matrix-synapse /etc/matrix-synapse/log.config
fi

# Generate signing key if it doesn't exist
if [ ! -f "/etc/matrix-synapse/homeserver.signing.key" ]; then
    echo -e "${BLUE}Generating Synapse signing key...${NC}"
    sudo -u matrix-synapse python3 -m synapse.matrix_signing_key \
        --server-name matrix-synapse \
        --output /etc/matrix-synapse/homeserver.signing.key
    echo -e "${GREEN}✓ Signing key generated${NC}"
fi

echo -e "${GREEN}✓ Synapse configured${NC}"
echo ""

# Configure Keycloak
echo -e "${BLUE}Configuring Keycloak...${NC}"

# Copy certificates to Keycloak
if [ -f "${PROJECT_DIR}/certs/server/keycloak.p12" ]; then
    sudo cp "${PROJECT_DIR}/certs/server/keycloak.p12" /opt/keycloak/conf/
    sudo chown keycloak:keycloak /opt/keycloak/conf/keycloak.p12
fi

# Copy configuration
if [ -f "${PROJECT_DIR}/configuration/Keycloak/keycloak.conf" ]; then
    sudo cp "${PROJECT_DIR}/configuration/Keycloak/keycloak.conf" /opt/keycloak/conf/
    sudo chown keycloak:keycloak /opt/keycloak/conf/keycloak.conf
fi

# Create systemd service for Keycloak
if [ -f "${PROJECT_DIR}/configuration/Keycloak/keycloak.service" ]; then
    sudo cp "${PROJECT_DIR}/configuration/Keycloak/keycloak.service" /etc/systemd/system/
    sudo systemctl daemon-reload
fi

echo -e "${GREEN}✓ Keycloak configured${NC}"
echo ""

# Configure Nginx
echo -e "${BLUE}Configuring Nginx...${NC}"

# Create Nginx configuration
sudo tee /etc/nginx/sites-available/matrix-emergency > /dev/null << 'EOF'
server {
    listen 80;
    server_name matrix.emergency.local;

    # Redirect to HTTPS
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name matrix.emergency.local;

    # SSL certificates
    ssl_certificate /etc/ssl/certs/matrix-emergency.crt;
    ssl_certificate_key /etc/ssl/private/matrix-emergency.key;
    ssl_client_certificate /etc/ssl/certs/emergency-ca.crt;

    # SSL configuration
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    # Client certificate verification (optional in normal mode)
    ssl_verify_client optional;

    # Synapse reverse proxy
    location /_matrix {
        proxy_pass http://localhost:8008;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    location /_synapse {
        proxy_pass http://localhost:8008;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    # Health check endpoint
    location /health {
        access_log off;
        return 200 "healthy\n";
        add_header Content-Type text/plain;
    }
}

server {
    listen 80;
    server_name keycloak.emergency.local;

    # Redirect to HTTPS
    return 301 https://$server_name$request_uri;
}

server {
    listen 443 ssl http2;
    server_name keycloak.emergency.local;

    # SSL certificates
    ssl_certificate /etc/ssl/certs/keycloak-emergency.crt;
    ssl_certificate_key /etc/ssl/private/keycloak-emergency.key;

    # SSL configuration
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;
    ssl_prefer_server_ciphers on;

    # Keycloak reverse proxy
    location / {
        proxy_pass http://localhost:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Port $server_port;
    }
}
EOF

# Enable site
sudo ln -sf /etc/nginx/sites-available/matrix-emergency /etc/nginx/sites-enabled/

# Copy certificates
if [ -f "${PROJECT_DIR}/certs/server/server.crt" ]; then
    sudo cp "${PROJECT_DIR}/certs/server/server.crt" /etc/ssl/certs/matrix-emergency.crt
fi
if [ -f "${PROJECT_DIR}/certs/server/server.key" ]; then
    sudo cp "${PROJECT_DIR}/certs/server/server.key" /etc/ssl/private/matrix-emergency.key
    sudo chmod 600 /etc/ssl/private/matrix-emergency.key
fi
if [ -f "${PROJECT_DIR}/certs/server/keycloak.crt" ]; then
    sudo cp "${PROJECT_DIR}/certs/server/keycloak.crt" /etc/ssl/certs/keycloak-emergency.crt
fi
if [ -f "${PROJECT_DIR}/certs/server/keycloak.key" ]; then
    sudo cp "${PROJECT_DIR}/certs/server/keycloak.key" /etc/ssl/private/keycloak-emergency.key
    sudo chmod 600 /etc/ssl/private/keycloak-emergency.key
fi
if [ -f "${PROJECT_DIR}/certs/ca.crt" ]; then
    sudo cp "${PROJECT_DIR}/certs/ca.crt" /etc/ssl/certs/emergency-ca.crt
fi

# Test Nginx configuration
sudo nginx -t

echo -e "${GREEN}✓ Nginx configured${NC}"
echo ""

# Start services
echo -e "${BLUE}Starting services...${NC}"

# Start PostgreSQL
sudo systemctl start postgresql
sudo systemctl enable postgresql
echo -e "${GREEN}✓ PostgreSQL started${NC}"

# Wait for PostgreSQL to be ready
echo -e "${BLUE}Waiting for PostgreSQL to be ready...${NC}"
sleep 5

# Start Synapse
sudo systemctl start matrix-synapse
sudo systemctl enable matrix-synapse
echo -e "${GREEN}✓ Synapse started${NC}"

# Wait for Synapse to be ready
echo -e "${BLUE}Waiting for Synapse to be ready...${NC}"
sleep 10

# Start Keycloak
sudo systemctl start keycloak
sudo systemctl enable keycloak
echo -e "${GREEN}✓ Keycloak started${NC}"

# Wait for Keycloak to be ready
echo -e "${BLUE}Waiting for Keycloak to be ready...${NC}"
sleep 15

# Start Nginx
sudo systemctl start nginx
sudo systemctl enable nginx
echo -e "${GREEN}✓ Nginx started${NC}"
echo ""

# Wait for all services to be healthy
echo -e "${BLUE}Waiting for services to be healthy...${NC}"
sleep 5

# Check service health
echo -e "${BLUE}Checking service health...${NC}"
sudo systemctl status postgresql --no-pager | head -5
sudo systemctl status matrix-synapse --no-pager | head -5
sudo systemctl status keycloak --no-pager | head -5
sudo systemctl status nginx --no-pager | head -5
echo ""

# Display deployment summary
echo -e "${GREEN}=== Deployment Complete ===${NC}"
echo ""
echo "Services are now running:"
echo "  - Synapse: https://matrix.emergency.local"
echo "  - Keycloak: https://keycloak.emergency.local"
echo ""
echo -e "${YELLOW}Next steps:${NC}"
echo "1. Access Keycloak admin console: https://keycloak.emergency.local/admin/"
echo "   Username: ${KEYCLOAK_ADMIN:-admin}"
echo "   Password: (from .env file)"
echo ""
echo "2. Import the realm configuration from ${PROJECT_DIR}/configuration/Keycloak/realm-export.json"
echo ""
echo "3. Configure X.509 authentication in Keycloak:"
echo "   - Go to Realm Settings > Authentication"
echo "   - Add X.509 Certificate authentication"
echo "   - Configure CA certificate: ${PROJECT_DIR}/certs/ca.crt"
echo ""
echo "4. Test the system:"
echo "   - Run: ./scripts/test-emergency-mode.sh"
echo ""
echo "5. Distribute client certificates to users"
echo ""
echo -e "${YELLOW}Important URLs:${NC}"
echo "  - Matrix Client API: https://matrix.emergency.local/_matrix/client/"
echo "  - Keycloak Console: https://keycloak.emergency.local/admin/"
echo "  - Synapse Admin API: https://matrix.emergency.local/_synapse/admin/"
echo ""
echo -e "${RED}SECURITY REMINDERS:${NC}"
echo "1. Change all default passwords in .env file"
echo "2. Store CA private key securely offline"
echo "3. Configure firewall rules"
echo "4. Enable SSL/TLS with proper certificates"
echo "5. Set up regular backups"
echo ""
echo -e "${GREEN}Deployment successful!${NC}"
echo ""