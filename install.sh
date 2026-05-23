#!/bin/bash
# =============================================================================
# Keycloak + OpenLDAP + phpLDAPadmin - Auto Installer
# Ubuntu 22.04 | Docker Compose
# =============================================================================

set -e

# ─── Warna log ───────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

LOG_FILE="$HOME/keycloak-install.log"

log()    { echo -e "${GREEN}[✔]${NC} $1" | tee -a "$LOG_FILE"; }
warn()   { echo -e "${YELLOW}[!]${NC} $1" | tee -a "$LOG_FILE"; }
error()  { echo -e "${RED}[✘]${NC} $1" | tee -a "$LOG_FILE"; exit 1; }
info()   { echo -e "${BLUE}[→]${NC} $1" | tee -a "$LOG_FILE"; }
header() { echo -e "\n${CYAN}━━━ $1 ━━━${NC}" | tee -a "$LOG_FILE"; }

# ─── Banner ──────────────────────────────────────────────────────────────────
clear
echo -e "${CYAN}"
cat << 'EOF'
  ██╗  ██╗███████╗██╗   ██╗ ██████╗██╗      ██████╗  █████╗ ██╗  ██╗
  ██║ ██╔╝██╔════╝╚██╗ ██╔╝██╔════╝██║     ██╔═══██╗██╔══██╗██║ ██╔╝
  █████╔╝ █████╗   ╚████╔╝ ██║     ██║     ██║   ██║███████║█████╔╝
  ██╔═██╗ ██╔══╝    ╚██╔╝  ██║     ██║     ██║   ██║██╔══██║██╔═██╗
  ██║  ██╗███████╗   ██║   ╚██████╗███████╗╚██████╔╝██║  ██║██║  ██╗
  ╚═╝  ╚═╝╚══════╝   ╚═╝    ╚═════╝╚══════╝ ╚═════╝ ╚═╝  ╚═╝╚═╝  ╚═╝
  + OpenLDAP + phpLDAPadmin | Auto Installer
EOF
echo -e "${NC}"
echo -e "Log disimpan di: ${YELLOW}$LOG_FILE${NC}\n"

# ─── Konfigurasi (edit sesuai kebutuhan) ─────────────────────────────────────
header "Konfigurasi"

# Deteksi IP publik otomatis
DETECTED_IP=$(curl -s ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')
info "IP terdeteksi: $DETECTED_IP"

INSTALL_DIR="$HOME/keycloak-ldap"
POSTGRES_DB="keycloak"
POSTGRES_USER="keycloak"
POSTGRES_PASSWORD="keycloak_pass123"
KC_ADMIN="admin"
KC_ADMIN_PASSWORD="Admin@1234"
KC_HOSTNAME="${DETECTED_IP}"
LDAP_ORGANISATION="My Company"
LDAP_DOMAIN="example.com"
LDAP_ADMIN_PASSWORD="ldap_admin123"

log "Direktori instalasi : $INSTALL_DIR"
log "IP Keycloak         : $KC_HOSTNAME"
log "Admin Keycloak      : $KC_ADMIN"
log "LDAP Domain         : $LDAP_DOMAIN"

# ─── 1. Update sistem ────────────────────────────────────────────────────────
header "1. Update sistem"
info "Menjalankan apt update & upgrade..."
sudo apt update -y >> "$LOG_FILE" 2>&1 && sudo apt upgrade -y >> "$LOG_FILE" 2>&1
log "Sistem berhasil diupdate"

# ─── 2. Install Docker ───────────────────────────────────────────────────────
header "2. Install Docker"

if command -v docker &>/dev/null; then
    warn "Docker sudah terinstall: $(docker --version)"
else
    info "Menginstall Docker..."
    curl -fsSL https://get.docker.com | sh >> "$LOG_FILE" 2>&1
    sudo usermod -aG docker "$USER"
    log "Docker berhasil diinstall: $(docker --version)"
fi

if docker compose version &>/dev/null; then
    log "Docker Compose tersedia: $(docker compose version)"
else
    info "Menginstall Docker Compose plugin..."
    sudo apt install -y docker-compose-plugin >> "$LOG_FILE" 2>&1
    log "Docker Compose berhasil diinstall"
fi

# ─── 3. Buat struktur direktori ──────────────────────────────────────────────
header "3. Membuat struktur direktori"

mkdir -p "$INSTALL_DIR/ldap"
cd "$INSTALL_DIR"
log "Direktori dibuat: $INSTALL_DIR"

# ─── 4. Buat file .env ───────────────────────────────────────────────────────
header "4. Membuat file .env"

cat > "$INSTALL_DIR/.env" << EOF
# PostgreSQL
POSTGRES_DB=${POSTGRES_DB}
POSTGRES_USER=${POSTGRES_USER}
POSTGRES_PASSWORD=${POSTGRES_PASSWORD}

# Keycloak
KC_ADMIN=${KC_ADMIN}
KC_ADMIN_PASSWORD=${KC_ADMIN_PASSWORD}
KC_HOSTNAME=${KC_HOSTNAME}

# OpenLDAP
LDAP_ORGANISATION=${LDAP_ORGANISATION}
LDAP_DOMAIN=${LDAP_DOMAIN}
LDAP_ADMIN_PASSWORD=${LDAP_ADMIN_PASSWORD}
EOF

log "File .env dibuat"

# ─── 5. Buat bootstrap.ldif ──────────────────────────────────────────────────
header "5. Membuat ldap/bootstrap.ldif"

# Generate password hash untuk user john (password: john123)
JOHN_PASS_HASH="{SSHA}$(echo -n 'john123salt' | openssl dgst -sha1 -binary | openssl enc -base64)"

cat > "$INSTALL_DIR/ldap/bootstrap.ldif" << EOF
# Organizational Units
dn: ou=users,dc=example,dc=com
objectClass: organizationalUnit
ou: users

dn: ou=groups,dc=example,dc=com
objectClass: organizationalUnit
ou: groups

# Group: developers
dn: cn=developers,ou=groups,dc=example,dc=com
objectClass: groupOfNames
cn: developers
member: uid=john,ou=users,dc=example,dc=com

# User: John Doe
dn: uid=john,ou=users,dc=example,dc=com
objectClass: inetOrgPerson
objectClass: posixAccount
objectClass: shadowAccount
uid: john
sn: Doe
givenName: John
cn: John Doe
displayName: John Doe
uidNumber: 10001
gidNumber: 10001
userPassword: ${JOHN_PASS_HASH}
loginShell: /bin/bash
homeDirectory: /home/john
mail: john@example.com
EOF

log "File ldap/bootstrap.ldif dibuat (password john: john123)"

# ─── 6. Buat docker-compose.yml ──────────────────────────────────────────────
header "6. Membuat docker-compose.yml"

cat > "$INSTALL_DIR/docker-compose.yml" << 'EOF'
services:

  # ─── PostgreSQL ────────────────────────────────────────────────────────────
  postgres:
    image: postgres:15-alpine
    container_name: kc_postgres
    restart: unless-stopped
    environment:
      POSTGRES_DB: ${POSTGRES_DB}
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
    volumes:
      - postgres_data:/var/lib/postgresql/data
    networks:
      - keycloak_net
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER} -d ${POSTGRES_DB}"]
      interval: 10s
      timeout: 5s
      retries: 5

  # ─── OpenLDAP ──────────────────────────────────────────────────────────────
  openldap:
    image: osixia/openldap:1.5.0
    container_name: kc_openldap
    restart: unless-stopped
    environment:
      LDAP_ORGANISATION: ${LDAP_ORGANISATION}
      LDAP_DOMAIN: ${LDAP_DOMAIN}
      LDAP_ADMIN_PASSWORD: ${LDAP_ADMIN_PASSWORD}
      LDAP_TLS: "false"
    volumes:
      - ldap_data:/var/lib/ldap
      - ldap_config:/etc/ldap/slapd.d
      - ./ldap/bootstrap.ldif:/container/service/slapd/assets/config/bootstrap/ldif/custom/bootstrap.ldif
    ports:
      - "389:389"
    networks:
      - keycloak_net
    command: --copy-service

  # ─── phpLDAPadmin ──────────────────────────────────────────────────────────
  phpldapadmin:
    image: osixia/phpldapadmin:latest
    container_name: kc_phpldapadmin
    restart: unless-stopped
    environment:
      PHPLDAPADMIN_LDAP_HOSTS: openldap
      PHPLDAPADMIN_HTTPS: "false"
    ports:
      - "8081:80"
    depends_on:
      - openldap
    networks:
      - keycloak_net

  # ─── Keycloak ──────────────────────────────────────────────────────────────
  keycloak:
    image: quay.io/keycloak/keycloak:24.0.3
    container_name: kc_keycloak
    restart: unless-stopped
    environment:
      KC_DB: postgres
      KC_DB_URL: jdbc:postgresql://postgres:5432/${POSTGRES_DB}
      KC_DB_USERNAME: ${POSTGRES_USER}
      KC_DB_PASSWORD: ${POSTGRES_PASSWORD}
      KEYCLOAK_ADMIN: ${KC_ADMIN}
      KEYCLOAK_ADMIN_PASSWORD: ${KC_ADMIN_PASSWORD}
      KC_HOSTNAME: ${KC_HOSTNAME}
      KC_HOSTNAME_STRICT: "false"
      KC_HOSTNAME_STRICT_HTTPS: "false"
      KC_HTTP_ENABLED: "true"
      KC_PROXY_HEADERS: ""
      KC_HTTP_RELATIVE_PATH: "/"
      KC_LOG_LEVEL: INFO
    ports:
      - "8080:8080"
    depends_on:
      postgres:
        condition: service_healthy
    networks:
      - keycloak_net
    command: start

volumes:
  postgres_data:
  ldap_data:
  ldap_config:

networks:
  keycloak_net:
    driver: bridge
EOF

log "File docker-compose.yml dibuat"

# ─── 7. Konfigurasi Firewall ─────────────────────────────────────────────────
header "7. Konfigurasi Firewall UFW"

sudo ufw allow 22/tcp   >> "$LOG_FILE" 2>&1   # SSH - JANGAN sampai terkunci
sudo ufw allow 8080/tcp >> "$LOG_FILE" 2>&1   # Keycloak
sudo ufw allow 8081/tcp >> "$LOG_FILE" 2>&1   # phpLDAPadmin
sudo ufw allow 389/tcp  >> "$LOG_FILE" 2>&1   # LDAP
sudo ufw --force enable >> "$LOG_FILE" 2>&1

log "Firewall UFW dikonfigurasi"
info "Port yang dibuka: 22 (SSH), 8080 (Keycloak), 8081 (phpLDAPadmin), 389 (LDAP)"

# ─── 8. Jalankan Stack ───────────────────────────────────────────────────────
header "8. Menjalankan Docker Stack"

cd "$INSTALL_DIR"

# Pastikan docker bisa dijalankan tanpa sudo (sesi baru)
if ! docker ps &>/dev/null; then
    warn "Menjalankan dengan sudo karena group docker belum aktif di sesi ini"
    DOCKER_CMD="sudo docker"
    COMPOSE_CMD="sudo docker compose"
else
    DOCKER_CMD="docker"
    COMPOSE_CMD="docker compose"
fi

info "Pull image docker (mungkin butuh beberapa menit)..."
$COMPOSE_CMD pull >> "$LOG_FILE" 2>&1
log "Image berhasil di-pull"

info "Menjalankan container..."
$COMPOSE_CMD up -d >> "$LOG_FILE" 2>&1
log "Container berhasil dijalankan"

# ─── 9. Fix HTTPS requirement via database ───────────────────────────────────
header "9. Disable HTTPS requirement"

info "Menunggu Keycloak siap (60 detik)..."
sleep 60

# Cek apakah Keycloak sudah bisa diakses
KC_READY=false
for i in {1..12}; do
    if curl -s -o /dev/null -w "%{http_code}" "http://localhost:8080/health" | grep -q "200\|301\|302"; then
        KC_READY=true
        break
    fi
    info "Menunggu Keycloak... ($i/12)"
    sleep 10
done

if [ "$KC_READY" = true ]; then
    # Disable SSL requirement via PostgreSQL
    $DOCKER_CMD exec kc_postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
        -c "UPDATE REALM SET ssl_required='NONE' WHERE id='master';" >> "$LOG_FILE" 2>&1 && \
        log "HTTPS requirement dinonaktifkan" || \
        warn "Gagal update SSL requirement, coba manual setelah install"

    $COMPOSE_CMD restart keycloak >> "$LOG_FILE" 2>&1
    log "Keycloak direstart"
else
    warn "Keycloak belum siap, jalankan manual:"
    warn "docker exec kc_postgres psql -U keycloak -d keycloak -c \"UPDATE REALM SET ssl_required='NONE' WHERE id='master';\""
    warn "docker compose restart keycloak"
fi

# ─── 10. Ringkasan ───────────────────────────────────────────────────────────
header "Instalasi Selesai"

echo ""
echo -e "${GREEN}╔══════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║              INSTALASI BERHASIL                         ║${NC}"
echo -e "${GREEN}╠══════════════════════════════════════════════════════════╣${NC}"
echo -e "${GREEN}║${NC} Keycloak Admin   : http://${KC_HOSTNAME}:8080/admin     "
echo -e "${GREEN}║${NC} Username         : ${KC_ADMIN}                           "
echo -e "${GREEN}║${NC} Password         : ${KC_ADMIN_PASSWORD}                  "
echo -e "${GREEN}║${NC}                                                          "
echo -e "${GREEN}║${NC} phpLDAPadmin     : http://${KC_HOSTNAME}:8081            "
echo -e "${GREEN}║${NC} LDAP Bind DN     : cn=admin,dc=example,dc=com            "
echo -e "${GREEN}║${NC} LDAP Password    : ${LDAP_ADMIN_PASSWORD}                "
echo -e "${GREEN}║${NC}                                                          "
echo -e "${GREEN}║${NC} User LDAP contoh : john / john123                        "
echo -e "${GREEN}║${NC}                                                          "
echo -e "${GREEN}║${NC} Log instalasi    : $LOG_FILE            "
echo -e "${GREEN}╚══════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${YELLOW}Langkah selanjutnya: Konfigurasi LDAP di Keycloak Admin Console${NC}"
echo -e "${YELLOW}Lihat README.md untuk panduan lengkap.${NC}"
echo ""

# Tampilkan status container
info "Status container:"
$COMPOSE_CMD ps
