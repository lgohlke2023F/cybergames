#!/bin/bash
# NCAE CyberGames 2026 — Scoring User Setup Script
# Creates all scoring users, sets passwords, and configures SSH key access
# Run as root: sudo bash setup_scoring_users.sh

set -e

PASSWORD="cnyrocks"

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

PUBKEY="ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCcM4aDj8Y4COv+f8bd2WsrIynlbRGgDj2+q9aBeW1Umj5euxnO1vWsjfkpKnyE/ORsI6gkkME9ojAzNAPquWMh2YG+n11FB1iZl2S6yuZB7dkVQZSKpVYwRvZv2RnYDQdcVnX9oWMiGrBWEAi4jxcYykz8nunaO2SxjEw scoring-engine"

if [[ $EUID -ne 0 ]]; then
    echo "[ERROR] This script must be run as root. Use: sudo bash $0"
    exit 1
fi

echo "============================================"
echo " NCAE Scoring User Setup"
echo "============================================"

for USER in "${USERS[@]}"; do
    echo ""
    echo "--- Processing: $USER ---"

    # Create user if they don't exist (no login shell restriction, needs SSH)
    if id "$USER" &>/dev/null; then
        echo "  [SKIP] User $USER already exists"
    else
        useradd -m -s /bin/bash "$USER"
        echo "  [OK]   Created user $USER"
    fi

    # Set password
    echo "$USER:$PASSWORD" | chpasswd
    echo "  [OK]   Password set"

    # Set up .ssh directory
    SSH_DIR="/home/$USER/.ssh"
    AUTH_KEYS="$SSH_DIR/authorized_keys"

    mkdir -p "$SSH_DIR"
    chmod 700 "$SSH_DIR"
    chown "$USER:$USER" "$SSH_DIR"

    # Add public key (avoid duplicates)
    if grep -qF "$PUBKEY" "$AUTH_KEYS" 2>/dev/null; then
        echo "  [SKIP] SSH key already present"
    else
        echo "$PUBKEY" >> "$AUTH_KEYS"
        echo "  [OK]   SSH public key added"
    fi

    chmod 600 "$AUTH_KEYS"
    chown "$USER:$USER" "$AUTH_KEYS"
done

echo ""
echo "============================================"
echo " Verifying SSH daemon config..."
echo "============================================"

SSHD_CONF="/etc/ssh/sshd_config"

# Ensure PubkeyAuthentication is enabled
if grep -qE "^PubkeyAuthentication\s+yes" "$SSHD_CONF"; then
    echo "[OK]   PubkeyAuthentication already enabled"
else
    # Comment out any existing line and append correct setting
    sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/' "$SSHD_CONF"
    grep -q "PubkeyAuthentication yes" "$SSHD_CONF" || echo "PubkeyAuthentication yes" >> "$SSHD_CONF"
    echo "[OK]   PubkeyAuthentication enabled in sshd_config"
fi

# Ensure AuthorizedKeysFile is set correctly
if grep -qE "^AuthorizedKeysFile" "$SSHD_CONF"; then
    echo "[OK]   AuthorizedKeysFile already configured"
else
    echo "AuthorizedKeysFile .ssh/authorized_keys" >> "$SSHD_CONF"
    echo "[OK]   AuthorizedKeysFile added to sshd_config"
fi

# Validate config before restarting
echo ""
echo "--- Validating sshd config ---"
if sshd -t; then
    echo "[OK]   sshd config is valid"
    systemctl restart sshd 2>/dev/null || service ssh restart 2>/dev/null || true
    echo "[OK]   sshd restarted"
else
    echo "[WARN] sshd config validation failed — NOT restarting sshd. Fix manually."
fi

echo ""
echo "============================================"
echo " Summary"
echo "============================================"
echo "Users created/updated: ${#USERS[@]}"
echo "Password:              $PASSWORD"
echo "SSH key installed to:  /home/<user>/.ssh/authorized_keys"
echo ""
echo "--- Spot check (id + authorized_keys) ---"
for USER in "${USERS[@]}"; do
    KEY_COUNT=$(grep -c "ssh-rsa" "/home/$USER/.ssh/authorized_keys" 2>/dev/null || echo 0)
    printf "  %-20s uid=%-6s keys=%s\n" "$USER" "$(id -u $USER)" "$KEY_COUNT"
done

echo ""
echo "[DONE] All scoring users configured."