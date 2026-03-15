#!/bin/bash
# NCAE CyberGames 2026 — SMB Scoring Setup Script
# Installs Samba, configures /mnt/files share, adds scoring users to Samba
# Run as root: sudo bash setup_smb.sh
# NOTE: Run setup_scoring_users.sh FIRST to create the Linux accounts

set -e

PASSWORD="cnyrocks"
SHARE_DIR="/mnt/files"
SHARE_NAME="files"

USERS=(
    clancy
    todd_k
    torch_bearer
    ned
    trash
    blurry_face
    nico
    keons
    sacarvo
    listo
    lisdn
    reisdro
    vetomo
    nills
    vialists
    simone_weil
    henri_cartan
    claude_chevalley
)

# Expected scored files — script will NOT create these, just verify they exist
SCORED_FILES=(
    addict_with_a_pen.data
    air_catcher.data
    anathema.data
    at_the_risk_of_feeling_dumb.data
    backslide.data
    .bandito.data
    be_concerned.data
    before_you_start_your_day.data
    bounce_man.data
    doubt.data
    car_radio.data
    center_mass.data
    chlorine.data
    choker.data
    christmas_saves_the_year.data
    city_walls.data
    the_contract.data
    cottonwood.data
)

if [[ $EUID -ne 0 ]]; then
    echo "[ERROR] Must be run as root. Use: sudo bash $0"
    exit 1
fi

echo "============================================"
echo " NCAE SMB Scoring Setup"
echo "============================================"

# ── 1. Install Samba ──────────────────────────────────────────────────────────
echo ""
echo "--- Installing Samba ---"
apt-get update -qq
apt-get install -y samba samba-common-bin
echo "[OK]   Samba installed"

# ── 2. Ensure share directory exists ─────────────────────────────────────────
echo ""
echo "--- Configuring share directory: $SHARE_DIR ---"
mkdir -p "$SHARE_DIR"

# Set permissions: world-writable + sticky bit
# Sticky bit prevents users from deleting each other's files
chmod 1777 "$SHARE_DIR"
echo "[OK]   $SHARE_DIR permissions set to 1777 (rwxrwxrwt)"

# ── 3. Build valid users list for smb.conf ───────────────────────────────────
VALID_USERS_LINE=$(IFS=", "; echo "${USERS[*]}")

# ── 4. Write smb.conf ─────────────────────────────────────────────────────────
echo ""
echo "--- Writing /etc/samba/smb.conf ---"
cp /etc/samba/smb.conf "/etc/samba/smb.conf.bak.$(date +%s)" 2>/dev/null || true

cat > /etc/samba/smb.conf << EOF
[global]
   workgroup = WORKGROUP
   server string = File Server
   server role = standalone server

   # Security
   security = user
   map to guest = Never
   restrict anonymous = 2

   # Disable SMB1 (insecure)
   server min protocol = SMB2

   # Logging
   log file = /var/log/samba/log.%m
   max log size = 1000
   logging = file

   # Performance
   socket options = TCP_NODELAY

[$SHARE_NAME]
   comment = Staff and Associates File Share
   path = $SHARE_DIR
   valid users = $VALID_USERS_LINE
   read only = No
   writable = Yes
   create mask = 0664
   directory mask = 0775
   browseable = Yes
EOF

echo "[OK]   smb.conf written"

# ── 5. Validate smb.conf ─────────────────────────────────────────────────────
echo ""
echo "--- Validating smb.conf ---"
if testparm -s /etc/samba/smb.conf 2>/dev/null; then
    echo "[OK]   smb.conf is valid"
else
    echo "[ERROR] smb.conf validation failed — check config manually"
    exit 1
fi

# ── 6. Add users to Samba (smbpasswd) ────────────────────────────────────────
echo ""
echo "--- Adding scoring users to Samba ---"
for USER in "${USERS[@]}"; do
    if ! id "$USER" &>/dev/null; then
        echo "  [WARN] Linux user $USER does not exist — skipping. Run setup_scoring_users.sh first."
        continue
    fi

    # -a adds user, -s reads password non-interactively, -e enables the account
    (echo "$PASSWORD"; echo "$PASSWORD") | smbpasswd -s -a "$USER" > /dev/null 2>&1
    smbpasswd -e "$USER" > /dev/null 2>&1
    echo "  [OK]   $USER"
done

# ── 7. Verify scored files exist (DO NOT overwrite) ──────────────────────────
echo ""
echo "--- Verifying scored files in $SHARE_DIR ---"
MISSING=0
for FILE in "${SCORED_FILES[@]}"; do
    FPATH="$SHARE_DIR/$FILE"
    if [[ -f "$FPATH" ]]; then
        echo "  [OK]   $FILE"
    else
        echo "  [MISS] $FILE — NOT FOUND"
        MISSING=$((MISSING + 1))
    fi
done

if [[ $MISSING -gt 0 ]]; then
    echo ""
    echo "  [WARN] $MISSING scored file(s) missing from $SHARE_DIR"
    echo "         DO NOT create placeholder files — contents are integrity-checked."
    echo "         Restore from backup or contact White Team."
fi

# ── 8. Start Samba services ───────────────────────────────────────────────────
echo ""
echo "--- Starting Samba services ---"
systemctl enable smbd nmbd
systemctl restart smbd nmbd
systemctl status smbd --no-pager -l | grep -E "Active:|Loaded:"
systemctl status nmbd --no-pager -l | grep -E "Active:|Loaded:"
echo "[OK]   smbd and nmbd running"

# ── 9. Open UFW ports if UFW is active ───────────────────────────────────────
echo ""
echo "--- Checking UFW firewall ---"
if ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow samba
    echo "[OK]   UFW: Samba rules added (139/tcp, 445/tcp, 137/udp, 138/udp)"
else
    echo "[INFO] UFW not active — no firewall rules added"
fi

# ── 10. Summary ───────────────────────────────────────────────────────────────
echo ""
echo "============================================"
echo " Summary"
echo "============================================"
echo "Share name:     [$SHARE_NAME]"
echo "Share path:     $SHARE_DIR"
echo "SMB password:   $PASSWORD"
echo "Ports:          445/tcp (SMB), 139/tcp (NetBIOS)"
echo ""
echo "--- Samba user database ---"
pdbedit -L 2>/dev/null | sort
echo ""
echo "--- Test login manually ---"
echo "  smbclient //<this_ip>/$SHARE_NAME -U clancy%$PASSWORD -c 'ls'"
echo ""
echo "[DONE] SMB setup complete."