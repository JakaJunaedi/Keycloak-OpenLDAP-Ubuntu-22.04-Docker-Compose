# Keycloak + OpenLDAP di Ubuntu 22.04 (Docker Compose)

Panduan instalasi lengkap Keycloak 24 dengan OpenLDAP dan phpLDAPadmin menggunakan Docker Compose di VPS Ubuntu 22.04.

---

## Prasyarat

| Kebutuhan | Versi minimum |
|---|---|
| Ubuntu | 22.04 LTS |
| RAM | 2 GB (rekomendasi 4 GB) |
| Storage | 20 GB |
| Docker | 24+ |
| Docker Compose | v2+ |

---

## Instalasi Otomatis

```bash
# 1. Clone atau copy file install.sh ke VPS
# 2. Beri izin eksekusi
chmod +x install.sh

# 3. Jalankan installer
./install.sh
```

Log instalasi tersimpan otomatis di `~/keycloak-install.log`.

---

## Instalasi Manual (Step by Step)

### 1. Persiapan VPS

```bash
sudo apt update && sudo apt upgrade -y
```

### 2. Install Docker

```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER
newgrp docker
```

Verifikasi:
```bash
docker --version
docker compose version
```

### 3. Buat Struktur Direktori

```bash
mkdir -p ~/keycloak-ldap/ldap
cd ~/keycloak-ldap
```

Struktur akhir:
```
keycloak-ldap/
├── docker-compose.yml
├── .env
└── ldap/
    └── bootstrap.ldif
```

### 4. Buat File `.env`

```bash
nano .env
```

```env
# PostgreSQL
POSTGRES_DB=keycloak
POSTGRES_USER=keycloak
POSTGRES_PASSWORD=keycloak_pass123

# Keycloak
KC_ADMIN=admin
KC_ADMIN_PASSWORD=Admin@1234
KC_HOSTNAME=103.93.161.252

# OpenLDAP
LDAP_ORGANISATION=My Company
LDAP_DOMAIN=example.com
LDAP_ADMIN_PASSWORD=ldap_admin123
```

> Ganti `KC_HOSTNAME` dengan IP publik atau domain VPS kamu.

### 5. Buat File `ldap/bootstrap.ldif`

```bash
nano ldap/bootstrap.ldif
```

```ldif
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
userPassword: {SSHA}password_hashed
loginShell: /bin/bash
homeDirectory: /home/john
mail: john@example.com
```

> Generate password hash: `slappasswd -s namapassword`

### 6. Buat File `docker-compose.yml`

```bash
nano docker-compose.yml
```

```yaml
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
      KC_HOSTNAME_STRICT: "false"
      KC_HOSTNAME_STRICT_HTTPS: "false"
      KC_HTTP_ENABLED: "true"
      KC_PROXY: none
      KC_SPI_COOKIE_SAME_SITE: Lax
      KC_LOG_LEVEL: INFO
    ports:
      - "8080:8080"
    depends_on:
      postgres:
        condition: service_healthy
    networks:
      - keycloak_net
    command: start --hostname-debug=true

volumes:
  postgres_data:
  ldap_data:
  ldap_config:

networks:
  keycloak_net:
    driver: bridge
```

### 7. Konfigurasi Firewall

```bash
sudo ufw allow 22/tcp    # SSH (wajib, jangan sampai terkunci)
sudo ufw allow 8080/tcp  # Keycloak
sudo ufw allow 8081/tcp  # phpLDAPadmin
sudo ufw allow 389/tcp   # LDAP
sudo ufw enable
```

### 8. Jalankan Stack

```bash
cd ~/keycloak-ldap
docker compose up -d
```

Pantau log Keycloak:
```bash
docker compose logs -f keycloak
```

Keycloak siap ketika muncul:
```
Keycloak 24.0.3 on JVM started in Xs. Listening on: http://0.0.0.0:8080
```

### 9. Disable HTTPS Requirement

Keycloak 24 secara default memaksa HTTPS. Jalankan ini setelah Keycloak siap:

```bash
docker exec kc_postgres psql -U keycloak -d keycloak \
  -c "UPDATE REALM SET ssl_required='NONE' WHERE id='master';"

docker compose restart keycloak
```

---

## Akses Layanan

| Layanan | URL | Credential |
|---|---|---|
| Keycloak Admin | `http://IP:8080/admin` | admin / Admin@1234 |
| phpLDAPadmin | `http://IP:8081` | cn=admin,dc=example,dc=com / ldap_admin123 |
| LDAP | `ldap://IP:389` | — |

---

## Konfigurasi LDAP di Keycloak

### 1. Login Keycloak Admin Console

Buka `http://IP:8080/admin` → login dengan admin.

### 2. Tambah LDAP Provider

Masuk ke **User Federation** → **Add provider** → pilih **ldap**

Isi form berikut:

**Required Settings:**

| Field | Value |
|---|---|
| UI display name | `openldap` |
| Vendor | `Other` |
| Connection URL | `ldap://openldap:389` |
| Bind type | `simple` |
| Bind DN | `cn=admin,dc=example,dc=com` |
| Bind credentials | `ldap_admin123` |

**LDAP Searching and Updating:**

| Field | Value |
|---|---|
| Edit mode | `READ_ONLY` |
| Users DN | `ou=users,dc=example,dc=com` |
| Username LDAP attribute | `uid` |
| RDN LDAP attribute | `uid` |
| UUID LDAP attribute | `entryUUID` |
| User object classes | `inetOrgPerson, posixAccount` |
| Search scope | `Subtree` |

### 3. Test & Simpan

Klik **Test connection** → pastikan sukses.
Klik **Test authentication** → isi credential admin LDAP.
Klik **Save**.

### 4. Sync User

Scroll ke bawah → klik **Action** → **Synchronize all users**.

Cek hasilnya di **Users** → **View all users**.

---

## Perintah Berguna

```bash
# Cek status semua container
docker compose ps

# Lihat log semua service
docker compose logs -f

# Lihat log Keycloak saja
docker compose logs -f keycloak

# Restart satu service
docker compose restart keycloak

# Stop semua
docker compose down

# Stop + hapus semua data (hati-hati!)
docker compose down -v
```

---

## Backup

```bash
# Backup database PostgreSQL
docker exec kc_postgres pg_dump -U keycloak keycloak \
  > backup_keycloak_$(date +%F).sql

# Backup data LDAP
docker exec kc_openldap slapcat \
  > backup_ldap_$(date +%F).ldif
```

---

## Troubleshooting

**Container Keycloak restart terus:**
```bash
docker compose logs keycloak | tail -50
```

**Error "HTTPS required" di browser:**
```bash
docker exec kc_postgres psql -U keycloak -d keycloak \
  -c "UPDATE REALM SET ssl_required='NONE' WHERE id='master';"
docker compose restart keycloak
```

**LDAP tidak terhubung:**
```bash
# Test koneksi LDAP dari dalam container Keycloak
docker exec kc_keycloak curl -v ldap://openldap:389
```

**Cek user LDAP langsung:**
```bash
docker exec kc_openldap ldapsearch \
  -x -H ldap://localhost \
  -D "cn=admin,dc=example,dc=com" \
  -w ldap_admin123 \
  -b "ou=users,dc=example,dc=com"
```

---

## Upgrade ke HTTPS (Produksi)

Jika sudah punya domain, aktifkan SSL dengan Nginx + Certbot:

```bash
sudo apt install nginx certbot python3-certbot-nginx -y
sudo certbot --nginx -d your-domain.com
```

Konfigurasi Nginx proxy ke Keycloak:

```nginx
server {
    listen 443 ssl;
    server_name your-domain.com;

    location / {
        proxy_pass http://localhost:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
    }
}
```

## Fix: Nonaktifkan HTTPS Requirement via CLI

```bash
# Masuk ke container keycloak
docker exec -it kc_keycloak bash

# Jalankan perintah ini di dalam container
/opt/keycloak/bin/kcadm.sh config credentials \
  --server http://localhost:8080 \
  --realm master \
  --user admin \
  --password Admin@1234

# Nonaktifkan HTTPS requirement untuk realm master
/opt/keycloak/bin/kcadm.sh update realms/master \
  -s sslRequired=NONE

exit
```

Update `.env`:
```env
KC_HOSTNAME=your-domain.com
```

Update `docker-compose.yml` environment Keycloak:
```yaml
KC_PROXY_HEADERS: xforwarded
KC_HOSTNAME_STRICT_HTTPS: "true"
```

Lalu restart:
```bash
docker compose down && docker compose up -d
```
