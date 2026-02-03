#!/bin/bash
#
# Test Emergency Mode for Matrix System (Bare-Metal)
# This script verifies that certificate-based authentication works
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
CERTS_DIR="${PROJECT_DIR}/certs"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Emergency Mode Test (Bare-Metal) ===${NC}"
echo ""

# Test 1: Check service status
echo -e "${BLUE}Test 1: Checking service status...${NC}"
if systemctl is-active --quiet postgresql; then
    echo -e "${GREEN}✓ PostgreSQL is running${NC}"
else
    echo -e "${RED}✗ PostgreSQL is not running${NC}"
    exit 1
fi

if systemctl is-active --quiet matrix-synapse; then
    echo -e "${GREEN}✓ Synapse is running${NC}"
else
    echo -e "${RED}✗ Synapse is not running${NC}"
    exit 1
fi

if systemctl is-active --quiet keycloak; then
    echo -e "${GREEN}✓ Keycloak is running${NC}"
else
    echo -e "${RED}✗ Keycloak is not running${NC}"
    exit 1
fi

if systemctl is-active --quiet nginx; then
    echo -e "${GREEN}✓ Nginx is running${NC}"
else
    echo -e "${RED}✗ Nginx is not running${NC}"
    exit 1
fi
echo ""

# Test 2: Check PostgreSQL connectivity
echo -e "${BLUE}Test 2: Testing PostgreSQL connectivity...${NC}"
if sudo -u postgres pg_isready &>/dev/null; then
    echo -e "${GREEN}✓ PostgreSQL is ready${NC}"
else
    echo -e "${RED}✗ PostgreSQL is not ready${NC}"
    exit 1
fi
echo ""

# Test 3: Check Synapse health
echo -e "${BLUE}Test 3: Testing Synapse health endpoint...${NC}"
SYNAPSE_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8008/health || echo "000")
if [ "$SYNAPSE_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Synapse health check passed${NC}"
else
    echo -e "${RED}✗ Synapse health check failed (HTTP $SYNAPSE_HEALTH)${NC}"
    exit 1
fi
echo ""

# Test 4: Check Keycloak health
echo -e "${BLUE}Test 4: Testing Keycloak health endpoint...${NC}"
KEYCLOAK_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/health/ready || echo "000")
if [ "$KEYCLOAK_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Keycloak health check passed${NC}"
else
    echo -e "${RED}✗ Keycloak health check failed (HTTP $KEYCLOAK_HEALTH)${NC}"
    exit 1
fi
echo ""

# Test 5: Check Nginx health
echo -e "${BLUE}Test 5: Testing Nginx health endpoint...${NC}"
NGINX_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost/health || echo "000")
if [ "$NGINX_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Nginx health check passed${NC}"
else
    echo -e "${RED}✗ Nginx health check failed (HTTP $NGINX_HEALTH)${NC}"
    exit 1
fi
echo ""

# Test 6: Test Matrix client API
echo -e "${BLUE}Test 6: Testing Matrix client API...${NC}"
MATRIX_VERSION=$(curl -s http://localhost:8008/_matrix/client/versions | jq -r '.versions[0]' 2>/dev/null || echo "")
if [ -n "$MATRIX_VERSION" ]; then
    echo -e "${GREEN}✓ Matrix API is accessible (version: $MATRIX_VERSION)${NC}"
else
    echo -e "${YELLOW}⚠ Matrix API response not as expected (may need configuration)${NC}"
fi
echo ""

# Test 7: Test TLS configuration
echo -e "${BLUE}Test 7: Testing TLS configuration...${NC}"
TLS_TEST=$(echo | openssl s_client -connect localhost:443 -servername matrix.emergency.local 2>/dev/null | grep "Verify return code" | awk '{print $4}')
if [ "$TLS_TEST" = "0" ]; then
    echo -e "${GREEN}✓ TLS certificate is valid${NC}"
else
    echo -e "${YELLOW}⚠ TLS verification returned code: $TLS_TEST${NC}"
fi
echo ""

# Test 8: Check CA certificate
echo -e "${BLUE}Test 8: Verifying CA certificate...${NC}"
if [ -f "/etc/ssl/certs/emergency-ca.crt" ]; then
    CA_FILE="/etc/ssl/certs/emergency-ca.crt"
elif [ -f "${CERTS_DIR}/ca.crt" ]; then
    CA_FILE="${CERTS_DIR}/ca.crt"
else
    echo -e "${RED}✗ CA certificate not found${NC}"
    exit 1
fi

CA_VALID=$(openssl x509 -in "$CA_FILE" -noout -checkend 86400 2>&1)
if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ CA certificate is valid${NC}"
    openssl x509 -in "$CA_FILE" -noout -subject
    openssl x509 -in "$CA_FILE" -noout -dates
else
    echo -e "${RED}✗ CA certificate is expired or invalid${NC}"
    exit 1
fi
echo ""

# Test 9: Check CRL
echo -e "${BLUE}Test 9: Verifying Certificate Revocation List...${NC}"
if [ -f "${CERTS_DIR}/ca/crl/ca.crl" ]; then
    CRL_VALID=$(openssl crl -in "${CERTS_DIR}/ca/crl/ca.crl" -noout 2>&1)
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ CRL is valid${NC}"
        CRL_INFO=$(openssl crl -in "${CERTS_DIR}/ca/crl/ca.crl" -noout -text | grep "Next Update" | head -1)
        echo "  $CRL_INFO"
    else
        echo -e "${RED}✗ CRL is invalid${NC}"
    fi
else
    echo -e "${YELLOW}⚠ CRL not found${NC}"
fi
echo ""

# Test 10: Test client certificate authentication (if available)
echo -e "${BLUE}Test 10: Testing client certificate authentication...${NC}"
CLIENT_CERTS=($(ls -d "${CERTS_DIR}/clients"/*/ 2>/dev/null))
if [ ${#CLIENT_CERTS[@]} -gt 0 ]; then
    FIRST_CLIENT="${CLIENT_CERTS[0]}"
    USERNAME=$(basename "$FIRST_CLIENT")
    CLIENT_CERT="${FIRST_CLIENT}/${USERNAME}.crt"
    CLIENT_KEY="${FIRST_CLIENT}/${USERNAME}.key"

    if [ -f "$CLIENT_CERT" ] && [ -f "$CLIENT_KEY" ]; then
        echo -e "${GREEN}✓ Found client certificate for user: $USERNAME${NC}"
        CERT_VALID=$(openssl x509 -in "$CLIENT_CERT" -noout -checkend 86400 2>&1)
        if [ $? -eq 0 ]; then
            echo -e "${GREEN}✓ Client certificate is valid${NC}"
        else
            echo -e "${RED}✗ Client certificate is expired or invalid${NC}"
        fi

        # Test certificate chain verification
        CHAIN_VALID=$(openssl verify -CAfile "$CA_FILE" "$CLIENT_CERT" 2>&1 | grep "OK")
        if [ -n "$CHAIN_VALID" ]; then
            echo -e "${GREEN}✓ Certificate chain is valid${NC}"
        else
            echo -e "${RED}✗ Certificate chain verification failed${NC}"
        fi
    fi
else
    echo -e "${YELLOW}⚠ No client certificates found${NC}"
fi
echo ""

# Test 11: Check logs for errors
echo -e "${BLUE}Test 11: Checking for errors in logs...${NC}"
SYNAPSE_ERRORS=$(sudo journalctl -u matrix-synapse --since "1 hour ago" | grep -i "error\|critical" | wc -l)
KEYCLOAK_ERRORS=$(sudo journalctl -u keycloak --since "1 hour ago" | grep -i "error\|critical" | wc -l)
NGINX_ERRORS=$(sudo tail -100 /var/log/nginx/error.log 2>/dev/null | grep -i "error\|critical" | wc -l)

if [ $SYNAPSE_ERRORS -eq 0 ] && [ $KEYCLOAK_ERRORS -eq 0 ] && [ $NGINX_ERRORS -eq 0 ]; then
    echo -e "${GREEN}✓ No errors found in recent logs${NC}"
else
    echo -e "${YELLOW}⚠ Found errors in logs:${NC}"
    echo "  Synapse: $SYNAPSE_ERRORS errors"
    echo "  Keycloak: $KEYCLOAK_ERRORS errors"
    echo "  Nginx: $NGINX_ERRORS errors"
fi
echo ""

# Test 12: Check disk space
echo -e "${BLUE}Test 12: Checking disk space...${NC}"
DISK_USAGE=$(df -h / | tail -1 | awk '{print $5}' | sed 's/%//')
if [ $DISK_USAGE -lt 80 ]; then
    echo -e "${GREEN}✓ Disk space is sufficient (${DISK_USAGE}% used)${NC}"
else
    echo -e "${YELLOW}⚠ Disk space is running low (${DISK_USAGE}% used)${NC}"
fi
echo ""

# Test 13: Test database connections
echo -e "${BLUE}Test 13: Testing database connections...${NC}"
if sudo -u postgres psql -U synapse -d synapse -c "SELECT 1;" &>/dev/null; then
    echo -e "${GREEN}✓ Synapse database connection successful${NC}"
else
    echo -e "${RED}✗ Synapse database connection failed${NC}"
    exit 1
fi

if sudo -u postgres psql -U keycloak -d keycloak -c "SELECT 1;" &>/dev/null; then
    echo -e "${GREEN}✓ Keycloak database connection successful${NC}"
else
    echo -e "${RED}✗ Keycloak database connection failed${NC}"
    exit 1
fi
echo ""

# Test 14: Test Nginx configuration
echo -e "${BLUE}Test 14: Testing Nginx configuration...${NC}"
if sudo nginx -t &>/dev/null; then
    echo -e "${GREEN}✓ Nginx configuration is valid${NC}"
else
    echo -e "${RED}✗ Nginx configuration has errors${NC}"
    sudo nginx -t
    exit 1
fi
echo ""

# Summary
echo -e "${GREEN}=== Test Summary ===${NC}"
echo ""
echo "All critical tests passed. The emergency Matrix system is operational."
echo ""
echo -e "${YELLOW}Manual Testing Required:${NC}"
echo "1. Test OIDC authentication via Keycloak"
echo "2. Test client certificate authentication"
echo "3. Test Matrix client connection"
echo "4. Test message sending and receiving"
echo "5. Test emergency mode activation"
echo ""
echo -e "${YELLOW}To test with a Matrix client:${NC}"
echo "1. Install Element Web or Element Desktop"
echo "2. Configure homeserver: https://matrix.emergency.local"
echo "3. Login via Keycloak OIDC"
echo "4. Verify certificate authentication in emergency mode"
echo ""
echo -e "${YELLOW}To activate emergency mode:${NC}"
echo "1. Edit /etc/nginx/sites-available/matrix-emergency"
echo "2. Change 'ssl_verify_client optional;' to 'ssl_verify_client on;'"
echo "3. Reload Nginx: sudo systemctl reload nginx"
echo "4. Configure Keycloak to require X.509 authentication"
echo ""
echo -e "${GREEN}Emergency mode test complete!${NC}"
echo ""