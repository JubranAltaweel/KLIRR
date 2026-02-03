#!/bin/bash
#
# Revoke Client Certificate for Emergency Matrix System
# Usage: ./revoke-cert.sh <username>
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
    echo -e "${RED}Usage: $0 <username>${NC}"
    exit 1
fi

USERNAME="$1"
CLIENT_DIR="${CERTS_DIR}/clients/${USERNAME}"
CLIENT_CERT="${CLIENT_DIR}/${USERNAME}.crt"

# Check if certificate exists
if [ ! -f "${CLIENT_CERT}" ]; then
    echo -e "${RED}Error: Certificate not found for user: ${USERNAME}${NC}"
    exit 1
fi

echo -e "${RED}=== Revoking Certificate for: ${USERNAME} ===${NC}"
echo ""

# Display certificate info before revocation
echo -e "${YELLOW}Certificate Information:${NC}"
openssl x509 -in "${CLIENT_CERT}" -noout -subject
openssl x509 -in "${CLIENT_CERT}" -noout -dates
echo ""

# Confirm revocation
read -p "Are you sure you want to revoke this certificate? (yes/no): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Revocation cancelled."
    exit 0
fi

# Prompt for CA key password
echo ""
echo "You will need the CA private key password to revoke this certificate."

# Revoke the certificate
echo -e "${GREEN}Revoking certificate...${NC}"
openssl ca -config "${CA_DIR}/ca.conf" -revoke "${CLIENT_CERT}"

# Generate new CRL
echo -e "${GREEN}Generating new CRL...${NC}"
openssl ca -config "${CA_DIR}/ca.conf" -gencrl -out "${CA_DIR}/crl/ca.crl"

# Move revoked certificate to archive
ARCHIVE_DIR="${CERTS_DIR}/revoked"
mkdir -p "${ARCHIVE_DIR}"
REVOKED_DIR="${ARCHIVE_DIR}/${USERNAME}-$(date +%Y%m%d-%H%M%S)"
mv "${CLIENT_DIR}" "${REVOKED_DIR}"

# Create revocation record
cat > "${REVOKED_DIR}/revocation-info.txt" << EOF
Certificate Revocation Record
============================
Username: ${USERNAME}
Revoked: $(date)
Reason: Manual revocation
Revoked By: $(whoami)
Original Location: ${CLIENT_DIR}

Certificate Details:
$(openssl x509 -in "${REVOKED_DIR}/${USERNAME}.crt" -noout -text | grep -A 5 "Subject:")
$(openssl x509 -in "${REVOKED_DIR}/${USERNAME}.crt" -noout -text | grep -A 2 "Validity:")
EOF

# Success message
echo ""
echo -e "${GREEN}=== Certificate Revoked Successfully ===${NC}"
echo ""
echo "Certificate for ${USERNAME} has been revoked."
echo "New CRL generated: ${CA_DIR}/crl/ca.crl"
echo "Revoked certificate archived: ${REVOKED_DIR}"
echo ""
echo -e "${YELLOW}IMPORTANT:${NC}"
echo "1. Distribute the new CRL to all services"
echo "2. Notify the user that their certificate has been revoked"
echo "3. Issue a new certificate if needed: ./generate-client-cert.sh ${USERNAME}"
echo "4. Update Keycloak with the new CRL"
echo ""

# Display CRL info
echo -e "${YELLOW}Current CRL Information:${NC}"
openssl crl -in "${CA_DIR}/crl/ca.crl" -text -noout | grep -A 10 "CRL:"
echo ""