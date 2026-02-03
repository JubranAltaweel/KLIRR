#!/bin/bash
#
# Setup Certificate Authority for Emergency Matrix System
# This script creates a local CA for issuing client certificates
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

echo -e "${GREEN}=== Emergency Matrix CA Setup ===${NC}"

# Create directories
mkdir -p "${CA_DIR}"/{certs,crl,newcerts,private}
mkdir -p "${CERTS_DIR}/clients"
mkdir -p "${CERTS_DIR}/server"

# Create database files
touch "${CA_DIR}/index.txt"
echo 1000 > "${CA_DIR}/serial"

# Configuration for CA
cat > "${CA_DIR}/ca.conf" << 'EOF'
[ ca ]
default_ca = CA_default

[ CA_default ]
dir               = ./ca
database          = $dir/index.txt
new_certs_dir     = $dir/newcerts
certificate       = $dir/certs/ca.crt
serial            = $dir/serial
private_key       = $dir/private/ca.key
RANDFILE          = $dir/private/.rand

default_md        = sha256
default_days      = 3650
default_crl_days  = 30

policy            = policy_match

[ policy_match ]
countryName             = match
stateOrProvinceName     = match
organizationName        = match
organizationalUnitName  = optional
commonName              = supplied
emailAddress            = optional

[ req ]
default_bits       = 4096
default_keyfile    = privkey.pem
distinguished_name = req_distinguished_name
attributes         = req_attributes
x509_extensions    = v3_ca
string_mask        = utf8only

[ req_distinguished_name ]
countryName                     = Country Name (2 letter code)
countryName_default             = SE
countryName_min                 = 2
countryName_max                 = 2

stateOrProvinceName             = State or Province Name (full name)
stateOrProvinceName_default     = Stockholm

localityName                    = Locality Name (eg, city)
localityName_default            = Stockholm

organizationName                = Organization Name (eg, company)
organizationName_default        = Emergency Communications

organizationalUnitName          = Organizational Unit Name (eg, section)
organizationalUnitName_default  = IT Security

commonName                      = Common Name (eg, YOUR name)
commonName_max                  = 64

emailAddress                    = Email Address
emailAddress_max                = 64

[ req_attributes ]

[ v3_ca ]
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid:always,issuer
basicConstraints       = critical,CA:true
keyUsage               = critical, digitalSignature, cRLSign, keyCertSign

[ v3_intermediate_ca ]
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid:always,issuer
basicConstraints       = critical,CA:true,pathlen:0
keyUsage               = critical, digitalSignature, cRLSign, keyCertSign

[ client_cert ]
basicConstraints       = CA:FALSE
nsCertType             = client, email
nsComment              = "OpenSSL Generated Client Certificate"
subjectKeyIdentifier   = hash
authorityKeyIdentifier = keyid,issuer
keyUsage               = critical, nonRepudiation, digitalSignature, keyEncipherment
extendedKeyUsage       = clientAuth, emailProtection
subjectAltName         = @alt_names

[ alt_names ]
DNS.1 = matrix.emergency.local
DNS.2 = keycloak.emergency.local
EOF

# Prompt for CA details
echo ""
echo -e "${YELLOW}CA Configuration${NC}"
read -p "Country Code [SE]: " COUNTRY
COUNTRY=${COUNTRY:-SE}

read -p "State/Province [Stockholm]: " STATE
STATE=${STATE:-Stockholm}

read -p "Locality [Stockholm]: " LOCALITY
LOCALITY=${LOCALITY:-Stockholm}

read -p "Organization [Emergency Communications]: " ORG
ORG=${ORG:-Emergency Communications}

read -p "Organizational Unit [IT Security]: " OU
OU=${OU:-IT Security}

read -p "Common Name [Emergency Matrix CA]: " CN
CN=${CN:-Emergency Matrix CA}

read -p "Email Address [ca@emergency.local]: " EMAIL
EMAIL=${EMAIL:-ca@emergency.local}

# Generate CA private key
echo ""
echo -e "${GREEN}Generating CA private key...${NC}"
openssl genrsa -aes256 -out "${CA_DIR}/private/ca.key" 4096

# Generate CA certificate
echo ""
echo -e "${GREEN}Generating CA certificate...${NC}"
openssl req -new -x509 -days 3650 -key "${CA_DIR}/private/ca.key" \
    -out "${CA_DIR}/certs/ca.crt" \
    -subj "/C=${COUNTRY}/ST=${STATE}/L=${LOCALITY}/O=${ORG}/OU=${OU}/CN=${CN}/emailAddress=${EMAIL}"

# Set proper permissions
chmod 600 "${CA_DIR}/private/ca.key"
chmod 644 "${CA_DIR}/certs/ca.crt"

# Display CA certificate info
echo ""
echo -e "${GREEN}=== CA Certificate Details ===${NC}"
openssl x509 -in "${CA_DIR}/certs/ca.crt" -text -noout | grep -A 2 "Subject:"

# Copy CA certificate to certs directory for easy access
cp "${CA_DIR}/certs/ca.crt" "${CERTS_DIR}/ca.crt"

# Create server certificate for Nginx
echo ""
echo -e "${GREEN}Generating server certificate for Nginx...${NC}"
openssl genrsa -out "${CERTS_DIR}/server/server.key" 2048

openssl req -new -key "${CERTS_DIR}/server/server.key" \
    -out "${CERTS_DIR}/server/server.csr" \
    -subj "/C=${COUNTRY}/ST=${STATE}/L=${LOCALITY}/O=${ORG}/OU=${OU}/CN=matrix.emergency.local"

openssl x509 -req -days 365 -in "${CERTS_DIR}/server/server.csr" \
    -CA "${CA_DIR}/certs/ca.crt" -CAkey "${CA_DIR}/private/ca.key" \
    -CAcreateserial -out "${CERTS_DIR}/server/server.crt" \
    -extfile "${CA_DIR}/ca.conf" -extensions v3_ca

chmod 600 "${CERTS_DIR}/server/server.key"
chmod 644 "${CERTS_DIR}/server/server.crt"

# Generate certificate for Keycloak
echo ""
echo -e "${GREEN}Generating certificate for Keycloak...${NC}"
openssl genrsa -out "${CERTS_DIR}/server/keycloak.key" 2048

openssl req -new -key "${CERTS_DIR}/server/keycloak.key" \
    -out "${CERTS_DIR}/server/keycloak.csr" \
    -subj "/C=${COUNTRY}/ST=${STATE}/L=${LOCALITY}/O=${ORG}/OU=${OU}/CN=keycloak.emergency.local"

openssl x509 -req -days 365 -in "${CERTS_DIR}/server/keycloak.csr" \
    -CA "${CA_DIR}/certs/ca.crt" -CAkey "${CA_DIR}/private/ca.key" \
    -CAcreateserial -out "${CERTS_DIR}/server/keycloak.crt" \
    -extfile "${CA_DIR}/ca.conf" -extensions v3_ca

chmod 600 "${CERTS_DIR}/server/keycloak.key"
chmod 644 "${CERTS_DIR}/server/keycloak.crt"

# Create PKCS#12 format for Keycloak (if needed)
echo ""
echo -e "${GREEN}Creating PKCS#12 bundle for Keycloak...${NC}"
read -s -p "Enter export password for Keycloak PKCS12: " PKCS12_PASS
echo ""
openssl pkcs12 -export -out "${CERTS_DIR}/server/keycloak.p12" \
    -inkey "${CERTS_DIR}/server/keycloak.key" \
    -in "${CERTS_DIR}/server/keycloak.crt" \
    -certfile "${CA_DIR}/certs/ca.crt" \
    -passout pass:"${PKCS12_PASS}"

# Create CRL configuration
cat > "${CA_DIR}/crl.conf" << 'EOF'
[ ca ]
default_ca = CA_default

[ CA_default ]
dir               = ./ca
database          = $dir/index.txt
new_certs_dir     = $dir/newcerts
certificate       = $dir/certs/ca.crt
serial            = $dir/serial
private_key       = $dir/private/ca.key
RANDFILE          = $dir/private/.rand

default_md        = sha256
default_crl_days  = 30
crl_extensions    = crl_ext

[ crl_ext ]
authorityKeyIdentifier=keyid:always,issuer
EOF

# Generate initial CRL
echo ""
echo -e "${GREEN}Generating initial CRL...${NC}"
openssl ca -config "${CA_DIR}/ca.conf" -gencrl -out "${CA_DIR}/crl/ca.crl"

# Create environment file with paths
cat > "${CERTS_DIR}/certs.env" << EOF
# Certificate paths for Emergency Matrix System
CA_DIR=${CA_DIR}
CA_CERT=${CA_DIR}/certs/ca.crt
CA_KEY=${CA_DIR}/private/ca.key
SERVER_CERT=${CERTS_DIR}/server/server.crt
SERVER_KEY=${CERTS_DIR}/server/server.key
KEYCLOAK_CERT=${CERTS_DIR}/server/keycloak.crt
KEYCLOAK_KEY=${CERTS_DIR}/server/keycloak.key
KEYCLOAK_PKCS12=${CERTS_DIR}/server/keycloak.p12
CLIENT_CERTS_DIR=${CERTS_DIR}/clients
CRL_FILE=${CA_DIR}/crl/ca.crl
EOF

# Success message
echo ""
echo -e "${GREEN}=== CA Setup Complete ===${NC}"
echo ""
echo "CA Certificate: ${CA_DIR}/certs/ca.crt"
echo "CA Private Key: ${CA_DIR}/private/ca.key"
echo "Server Certificate: ${CERTS_DIR}/server/server.crt"
echo "Keycloak Certificate: ${CERTS_DIR}/server/keycloak.crt"
echo "Keycloak PKCS12: ${CERTS_DIR}/server/keycloak.p12"
echo "CRL: ${CA_DIR}/crl/ca.crl"
echo ""
echo -e "${YELLOW}IMPORTANT SECURITY NOTES:${NC}"
echo "1. Store the CA private key (${CA_DIR}/private/ca.key) in a secure, offline location"
echo "2. Backup the CA certificate and private key to multiple secure locations"
echo "3. Never share the CA private key with anyone"
echo "4. Keep the PKCS12 password secure"
echo "5. Rotate the CA certificate annually"
echo ""
echo -e "${GREEN}Next steps:${NC}"
echo "1. Distribute CA certificate to all client devices"
echo "2. Generate client certificates using: ./generate-client-cert.sh <username>"
echo "3. Configure services to trust the CA certificate"
echo ""