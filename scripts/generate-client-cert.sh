#!/bin/bash
#
# Generate Client Certificate for Emergency Matrix System
# Usage: ./generate-client-cert.sh <username> [email] [department]
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="${SCRIPT_DIR}/../certs"
CA_DIR="${CERTS_DIR}/ca"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check if CA exists
if [ ! -f "${CA_DIR}/certs/ca.crt" ]; then
    echo -e "${RED}Error: CA not found. Please run ./setup-ca.sh first.${NC}"
    exit 1
fi

# Check username argument
if [ -z "$1" ]; then
    echo -e "${RED}Usage: $0 <username> [email] [department]${NC}"
    echo ""
    echo "Example:"
    echo "  $0 john.doe john.doe@emergency.local IT"
    exit 1
fi

USERNAME="$1"
EMAIL="${2:-${USERNAME}@emergency.local}"
DEPARTMENT="${3:-General}"
CLIENT_DIR="${CERTS_DIR}/clients/${USERNAME}"

# Create client directory
mkdir -p "${CLIENT_DIR}"

echo -e "${GREEN}=== Generating Client Certificate for: ${USERNAME} ===${NC}"
echo ""

# Load CA configuration
source "${CERTS_DIR}/certs.env" 2>/dev/null || true

# Get CA details for consistency
COUNTRY=$(openssl x509 -in "${CA_DIR}/certs/ca.crt" -noout -subject | sed -n 's/.*\/C=\([^/]*\).*/\1/p')
STATE=$(openssl x509 -in "${CA_DIR}/certs/ca.crt" -noout -subject | sed -n 's/.*\/ST=\([^/]*\).*/\1/p')
LOCALITY=$(openssl x509 -in "${CA_DIR}/certs/ca.crt" -noout -subject | sed -n 's/.*\/L=\([^/]*\).*/\1/p')
ORG=$(openssl x509 -in "${CA_DIR}/certs/ca.crt" -noout -subject | sed -n 's/.*\/O=\([^/]*\).*/\1/p')

# Generate client private key
echo -e "${GREEN}Generating private key for ${USERNAME}...${NC}"
openssl genrsa -out "${CLIENT_DIR}/${USERNAME}.key" 2048

# Generate certificate signing request
echo -e "${GREEN}Generating CSR for ${USERNAME}...${NC}"
openssl req -new -key "${CLIENT_DIR}/${USERNAME}.key" \
    -out "${CLIENT_DIR}/${USERNAME}.csr" \
    -subj "/C=${COUNTRY}/ST=${STATE}/L=${LOCALITY}/O=${ORG}/OU=${DEPARTMENT}/CN=${USERNAME}/emailAddress=${EMAIL}"

# Sign the certificate with CA
echo -e "${GREEN}Signing certificate with CA...${NC}"
openssl x509 -req -days 90 -in "${CLIENT_DIR}/${USERNAME}.csr" \
    -CA "${CA_DIR}/certs/ca.crt" -CAkey "${CA_DIR}/private/ca.key" \
    -CAcreateserial -out "${CLIENT_DIR}/${USERNAME}.crt" \
    -extfile "${CA_DIR}/ca.conf" -extensions client_cert

# Set proper permissions
chmod 600 "${CLIENT_DIR}/${USERNAME}.key"
chmod 644 "${CLIENT_DIR}/${USERNAME}.crt"

# Generate PKCS#12 bundle for easy import
echo -e "${GREEN}Creating PKCS#12 bundle...${NC}"
read -s -p "Enter export password for ${USERNAME} (leave empty for no password): " PKCS12_PASS
echo ""
if [ -z "$PKCS12_PASS" ]; then
    PKCS12_PASS="${USERNAME}"
fi

openssl pkcs12 -export -out "${CLIENT_DIR}/${USERNAME}.p12" \
    -inkey "${CLIENT_DIR}/${USERNAME}.key" \
    -in "${CLIENT_DIR}/${USERNAME}.crt" \
    -certfile "${CA_DIR}/certs/ca.crt" \
    -passout pass:"${PKCS12_PASS}"

# Create PEM bundle for some clients
cat "${CLIENT_DIR}/${USERNAME}.crt" "${CLIENT_DIR}/${USERNAME}.key" > "${CLIENT_DIR}/${USERNAME}.pem"
chmod 600 "${CLIENT_DIR}/${USERNAME}.pem"

# Create client configuration file
cat > "${CLIENT_DIR}/client-info.txt" << EOF
Client Certificate Information
================================
Username: ${USERNAME}
Email: ${EMAIL}
Department: ${DEPARTMENT}
Certificate: ${USERNAME}.crt
Private Key: ${USERNAME}.key
PKCS#12 Bundle: ${USERNAME}.p12
PEM Bundle: ${USERNAME}.pem
Created: $(date)
Expires: $(date -d "+90 days" +%Y-%m-%d)

Certificate Details:
$(openssl x509 -in "${CLIENT_DIR}/${USERNAME}.crt" -noout -text | grep -A 2 "Subject:")
$(openssl x509 -in "${CLIENT_DIR}/${USERNAME}.crt" -noout -text | grep -A 2 "Validity:")
EOF

# Display certificate info
echo ""
echo -e "${GREEN}=== Certificate Generated Successfully ===${NC}"
echo ""
echo "Files created in: ${CLIENT_DIR}"
echo "  - ${USERNAME}.crt   (Certificate)"
echo "  - ${USERNAME}.key   (Private Key)"
echo "  - ${USERNAME}.p12   (PKCS#12 Bundle)"
echo "  - ${USERNAME}.pem   (PEM Bundle)"
echo ""
echo -e "${YELLOW}Certificate Details:${NC}"
openssl x509 -in "${CLIENT_DIR}/${USERNAME}.crt" -noout -subject
openssl x509 -in "${CLIENT_DIR}/${USERNAME}.crt" -noout -dates
echo ""
echo -e "${YELLOW}Fingerprint:${NC}"
openssl x509 -in "${CLIENT_DIR}/${USERNAME}.crt" -noout -fingerprint -sha256
echo ""
echo -e "${GREEN}Distribution Instructions:${NC}"
echo "1. Send ${USERNAME}.p12 to the user (password: ${PKCS12_PASS})"
echo "2. Provide the user with the CA certificate: ${CA_DIR}/certs/ca.crt"
echo "3. Instructions for importing certificates:"
echo "   - Windows: Double-click .p12 file, follow import wizard"
echo "   - macOS: Double-click .p12 file, add to Keychain"
echo "   - Linux: Use 'openssl pkcs12 -in file.p12 -out client.pem -nodes'"
echo "   - Mobile: Send via secure channel, install in device settings"
echo ""
echo -e "${RED}SECURITY WARNING:${NC}"
echo "1. Never share the private key (${USERNAME}.key) with anyone"
echo "2. The PKCS#12 password should be transmitted securely"
echo "3. Certificates expire in 90 days - rotate regularly"
echo "4. Revoke compromised certificates immediately"
echo ""
echo -e "${GREEN}Next steps:${NC}"
echo "1. Test the certificate: ./test-client-cert.sh ${USERNAME}"
echo "2. Configure Matrix client to use the certificate"
echo "3. Document certificate distribution in your records"
echo ""