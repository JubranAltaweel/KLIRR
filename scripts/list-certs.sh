#!/bin/bash
#
# List all client certificates
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="${SCRIPT_DIR}/../certs"
CLIENTS_DIR="${CERTS_DIR}/clients"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== Client Certificates ===${NC}"
echo ""

if [ ! -d "${CLIENTS_DIR}" ]; then
    echo -e "${RED}No client certificates directory found.${NC}"
    exit 1
fi

# Count certificates
CERT_COUNT=$(find "${CLIENTS_DIR}" -name "*.crt" | wc -l)

if [ $CERT_COUNT -eq 0 ]; then
    echo -e "${YELLOW}No client certificates found.${NC}"
    exit 0
fi

echo -e "${BLUE}Found $CERT_COUNT client certificate(s):${NC}"
echo ""

# List all certificates
for cert_file in "${CLIENTS_DIR}"/*/*.crt; do
    if [ -f "$cert_file" ]; then
        USERNAME=$(basename "$(dirname "$cert_file")")
        echo -e "${GREEN}Username: $USERNAME${NC}"

        # Get certificate details
        SUBJECT=$(openssl x509 -in "$cert_file" -noout -subject | sed 's/subject=//')
        ISSUER=$(openssl x509 -in "$cert_file" -noout -issuer | sed 's/issuer=//')
        START_DATE=$(openssl x509 -in "$cert_file" -noout -startdate | sed 's/notBefore=//')
        EXPIRY_DATE=$(openssl x509 -in "$cert_file" -noout -enddate | sed 's/notAfter=//')
        SERIAL=$(openssl x509 -in "$cert_file" -noout -serial | sed 's/serial=')
        FINGERPRINT=$(openssl x509 -in "$cert_file" -noout -fingerprint -sha256 | sed 's/SHA256 Fingerprint=//')

        echo "  Subject: $SUBJECT"
        echo "  Issuer: $ISSUER"
        echo "  Valid From: $START_DATE"
        echo "  Expires: $EXPIRY_DATE"
        echo "  Serial: $SERIAL"
        echo "  Fingerprint: $FINGERPRINT"

        # Check if certificate is expired
        if openssl x509 -in "$cert_file" -checkend 0 2>/dev/null; then
            echo -e "  Status: ${GREEN}Valid${NC}"
        else
            echo -e "  Status: ${RED}EXPIRED${NC}"
        fi

        # Check if certificate is revoked
        if [ -f "${CERTS_DIR}/ca/crl/ca.crl" ]; then
            if openssl crl -in "${CERTS_DIR}/ca/crl/ca.crl" -noout -text | grep -q "$SERIAL"; then
                echo -e "  Revoked: ${RED}YES${NC}"
            else
                echo -e "  Revoked: ${GREEN}NO${NC}"
            fi
        fi

        echo ""
    fi
done

# Summary
echo -e "${BLUE}Summary:${NC}"
echo "  Total certificates: $CERT_COUNT"
echo "  Certificate directory: ${CLIENTS_DIR}"
echo "  CA certificate: ${CERTS_DIR}/ca.crt"
echo "  CRL: ${CERTS_DIR}/ca/crl/ca.crl"
echo ""