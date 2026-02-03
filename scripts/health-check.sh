#!/bin/bash
#
# Health Check for Emergency Matrix System (Bare-Metal)
# Usage: ./health-check.sh [detailed]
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

DETAILED="${1:-false}"

echo -e "${GREEN}=== Emergency Matrix Health Check (Bare-Metal) ===${NC}"
echo ""

# Overall health status
OVERALL_HEALTH="healthy"
ISSUES=0

# Function to check service health
check_service() {
    local service=$1
    local name=$2

    echo -e "${BLUE}Checking ${name}...${NC}"

    if systemctl is-active --quiet "$service"; then
        echo -e "${GREEN}✓ ${name} is running${NC}"
        return 0
    else
        echo -e "${RED}✗ ${name} is not running${NC}"
        OVERALL_HEALTH="unhealthy"
        ((ISSUES++))
        return 1
    fi
}

# Check all services
check_service "postgresql" "PostgreSQL"
check_service "matrix-synapse" "Synapse"
check_service "keycloak" "Keycloak"
check_service "nginx" "Nginx"

echo ""

# Check PostgreSQL
echo -e "${BLUE}Checking PostgreSQL connectivity...${NC}"
if sudo -u postgres pg_isready &>/dev/null; then
    echo -e "${GREEN}✓ PostgreSQL is ready${NC}"
else
    echo -e "${RED}✗ PostgreSQL is not ready${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check Synapse health endpoint
echo -e "${BLUE}Checking Synapse health endpoint...${NC}"
SYNAPSE_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8008/health 2>/dev/null || echo "000")
if [ "$SYNAPSE_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Synapse health check passed (HTTP 200)${NC}"
else
    echo -e "${RED}✗ Synapse health check failed (HTTP $SYNAPSE_HEALTH)${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check Keycloak health endpoint
echo -e "${BLUE}Checking Keycloak health endpoint...${NC}"
KEYCLOAK_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/health/ready 2>/dev/null || echo "000")
if [ "$KEYCLOAK_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Keycloak health check passed (HTTP 200)${NC}"
else
    echo -e "${RED}✗ Keycloak health check failed (HTTP $KEYCLOAK_HEALTH)${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check Nginx health endpoint
echo -e "${BLUE}Checking Nginx health endpoint...${NC}"
NGINX_HEALTH=$(curl -s -o /dev/null -w "%{http_code}" http://localhost/health 2>/dev/null || echo "000")
if [ "$NGINX_HEALTH" = "200" ]; then
    echo -e "${GREEN}✓ Nginx health check passed (HTTP 200)${NC}"
else
    echo -e "${RED}✗ Nginx health check failed (HTTP $NGINX_HEALTH)${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check TLS certificates
echo -e "${BLUE}Checking TLS certificates...${NC}"
if [ -f "/etc/ssl/certs/matrix-emergency.crt" ]; then
    CERT_VALID=$(openssl x509 -in "/etc/ssl/certs/matrix-emergency.crt" -noout -checkend 86400 2>&1)
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ Server certificate is valid${NC}"
        EXPIRY=$(openssl x509 -in "/etc/ssl/certs/matrix-emergency.crt" -noout -enddate | cut -d= -f2)
        echo "  Expires: $EXPIRY"
    else
        echo -e "${RED}✗ Server certificate is expired or expiring soon${NC}"
        OVERALL_HEALTH="degraded"
        ((ISSUES++))
    fi
else
    echo -e "${RED}✗ Server certificate not found${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check CA certificate
echo -e "${BLUE}Checking CA certificate...${NC}"
if [ -f "/etc/ssl/certs/emergency-ca.crt" ]; then
    CA_VALID=$(openssl x509 -in "/etc/ssl/certs/emergency-ca.crt" -noout -checkend 2592000 2>&1)
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ CA certificate is valid${NC}"
        EXPIRY=$(openssl x509 -in "/etc/ssl/certs/emergency-ca.crt" -noout -enddate | cut -d= -f2)
        echo "  Expires: $EXPIRY"
    else
        echo -e "${YELLOW}⚠ CA certificate is expiring within 30 days${NC}"
        OVERALL_HEALTH="degraded"
        ((ISSUES++))
    fi
elif [ -f "${PROJECT_DIR}/certs/ca.crt" ]; then
    CA_VALID=$(openssl x509 -in "${PROJECT_DIR}/certs/ca.crt" -noout -checkend 2592000 2>&1)
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}✓ CA certificate is valid${NC}"
        EXPIRY=$(openssl x509 -in "${PROJECT_DIR}/certs/ca.crt" -noout -enddate | cut -d= -f2)
        echo "  Expires: $EXPIRY"
    else
        echo -e "${YELLOW}⚠ CA certificate is expiring within 30 days${NC}"
        OVERALL_HEALTH="degraded"
        ((ISSUES++))
    fi
else
    echo -e "${RED}✗ CA certificate not found${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check disk space
echo -e "${BLUE}Checking disk space...${NC}"
DISK_USAGE=$(df -h / | tail -1 | awk '{print $5}' | sed 's/%//')
if [ $DISK_USAGE -lt 80 ]; then
    echo -e "${GREEN}✓ Disk space is sufficient (${DISK_USAGE}% used)${NC}"
elif [ $DISK_USAGE -lt 90 ]; then
    echo -e "${YELLOW}⚠ Disk space is getting low (${DISK_USAGE}% used)${NC}"
    OVERALL_HEALTH="degraded"
    ((ISSUES++))
else
    echo -e "${RED}✗ Disk space is critically low (${DISK_USAGE}% used)${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check memory usage
echo -e "${BLUE}Checking memory usage...${NC}"
MEM_TOTAL=$(free -m | awk 'NR==2{print $2}')
MEM_USED=$(free -m | awk 'NR==2{print $3}')
MEM_PERCENT=$((MEM_USED * 100 / MEM_TOTAL))

if [ $MEM_PERCENT -lt 80 ]; then
    echo -e "${GREEN}✓ Memory usage is normal (${MEM_PERCENT}%)${NC}"
elif [ $MEM_PERCENT -lt 90 ]; then
    echo -e "${YELLOW}⚠ Memory usage is high (${MEM_PERCENT}%)${NC}"
    OVERALL_HEALTH="degraded"
    ((ISSUES++))
else
    echo -e "${RED}✗ Memory usage is critical (${MEM_PERCENT}%)${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Check for recent errors in logs
if [ "$DETAILED" = "true" ]; then
    echo -e "${BLUE}Checking for recent errors in logs...${NC}"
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
        OVERALL_HEALTH="degraded"
        ((ISSUES++))
    fi
    echo ""
fi

# Check client certificates
echo -e "${BLUE}Checking client certificates...${NC}"
if [ -d "${PROJECT_DIR}/certs/clients" ]; then
    CERT_COUNT=$(find "${PROJECT_DIR}/certs/clients" -name "*.crt" | wc -l)
    EXPIRED_CERTS=0

    for cert in "${PROJECT_DIR}/certs/clients"/*/*.crt; do
        if [ -f "$cert" ]; then
            if ! openssl x509 -in "$cert" -checkend 0 &>/dev/null; then
                ((EXPIRED_CERTS++))
            fi
        fi
    done

    if [ $CERT_COUNT -gt 0 ]; then
        echo -e "${GREEN}✓ Found $CERT_COUNT client certificate(s)${NC}"
        if [ $EXPIRED_CERTS -gt 0 ]; then
            echo -e "${YELLOW}⚠ $EXPIRED_CERTS certificate(s) are expired${NC}"
            OVERALL_HEALTH="degraded"
            ((ISSUES++))
        fi
    else
        echo -e "${YELLOW}⚠ No client certificates found${NC}"
    fi
else
    echo -e "${YELLOW}⚠ Client certificates directory not found${NC}"
fi

echo ""

# Check database connections
echo -e "${BLUE}Checking database connections...${NC}"
if sudo -u postgres psql -U synapse -d synapse -c "SELECT 1;" &>/dev/null; then
    echo -e "${GREEN}✓ Synapse database connection successful${NC}"
else
    echo -e "${RED}✗ Synapse database connection failed${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

if sudo -u postgres psql -U keycloak -d keycloak -c "SELECT 1;" &>/dev/null; then
    echo -e "${GREEN}✓ Keycloak database connection successful${NC}"
else
    echo -e "${RED}✗ Keycloak database connection failed${NC}"
    OVERALL_HEALTH="unhealthy"
    ((ISSUES++))
fi

echo ""

# Summary
echo -e "${GREEN}=== Health Check Summary ===${NC}"
echo ""

if [ "$OVERALL_HEALTH" = "healthy" ]; then
    echo -e "${GREEN}✓ All systems operational${NC}"
    echo "Status: Healthy"
    echo "Issues: 0"
    exit 0
elif [ "$OVERALL_HEALTH" = "degraded" ]; then
    echo -e "${YELLOW}⚠ System is operational but has issues${NC}"
    echo "Status: Degraded"
    echo "Issues: $ISSUES"
    exit 1
else
    echo -e "${RED}✗ System has critical issues${NC}"
    echo "Status: Unhealthy"
    echo "Issues: $ISSUES"
    exit 2
fi