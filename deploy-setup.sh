#!/usr/bin/env bash
set -euo pipefail

# Palette (256-color + bold for clean terminal UI)
BOLD='\033[1m'
DIM='\033[2m'
GREEN='\033[38;5;42m'
LIME='\033[38;5;155m'
YELLOW='\033[38;5;221m'
ORANGE='\033[38;5;208m'
RED='\033[38;5;203m'
CYAN='\033[38;5;45m'
BLUE='\033[38;5;75m'
MAGENTA='\033[38;5;177m'
WHITE='\033[38;5;255m'
NC='\033[0m'

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
fi

log_info()    { echo -e "  ${CYAN}▸${NC} ${WHITE}$1${NC}"; }
log_success() { echo -e "  ${GREEN}✔${NC} ${BOLD}${GREEN}$1${NC}"; }
log_warn()    { echo -e "  ${YELLOW}⚠${NC} ${YELLOW}$1${NC}"; }
log_error()   { echo -e "  ${RED}✖${NC} ${BOLD}${RED}$1${NC}"; }

banner() {
    echo -e "\n${MAGENTA}${BOLD}╔══════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${MAGENTA}${BOLD}║${NC}  ${WHITE}${BOLD}🚀 NEXT.JS VPS AUTO-DEPLOY & CI/CD SETUP WIZARD (FULL GUIDE)${NC}   ${MAGENTA}${BOLD}║${NC}"
    echo -e "${MAGENTA}${BOLD}║${NC}  ${DIM}${CYAN}Ubuntu • Nginx • PM2 • UFW • Fail2Ban • SSL • GitHub Actions${NC}   ${MAGENTA}${BOLD}║${NC}"
    echo -e "${MAGENTA}${BOLD}╚══════════════════════════════════════════════════════════════════╝${NC}"
}

step_header() {
    echo -e "\n${BLUE}${BOLD}┌──────────────────────────────────────────────────────────────────┐${NC}"
    echo -e "${BLUE}${BOLD}│${NC} ${LIME}${BOLD}$1${NC}"
    echo -e "${BLUE}${BOLD}└──────────────────────────────────────────────────────────────────┘${NC}"
}

step_guide() {
    local title="$1"
    shift
    echo -e "  ${MAGENTA}${BOLD}📘 FULL STEP GUIDE — ${title}${NC}"
    for line in "$@"; do
        echo -e "     ${CYAN}•${NC} ${WHITE}${line}${NC}"
    done
    echo ""
}

action_box() {
    echo -e "\n  ${ORANGE}${BOLD}▶ ACTION REQUIRED — $1${NC}"
    shift
    for line in "$@"; do
        echo -e "    ${YELLOW}▸${NC} ${WHITE}$line${NC}"
    done
    echo -e "  ${DIM}──────────────────────────────────────────────────────────────────${NC}"
}

run_cmd() {
    if [[ "$DRY_RUN" == true ]]; then
        echo -e "  ${YELLOW}${BOLD}[DRY-RUN]${NC} ${DIM}$*${NC}"
    else
        eval "$@"
    fi
}

banner

if [[ "$DRY_RUN" == true ]]; then
    log_warn "DRY-RUN mode is active: commands will be previewed without modifying the system."
elif [[ "$EUID" -ne 0 ]]; then
    log_error "Root privileges required. Please run as root or via: sudo ./deploy-setup.sh"
    exit 1
fi

# ---------------------------------------------------------
# STEP 0: Gather Inputs
# ---------------------------------------------------------
step_header "STEP 0 • Project & Server Configuration"
step_guide "Collects all parameters needed across all steps so you do not get interrupted mid-build." \
    "1) APP_NAME: Lowercase/dash name without spaces. Used for /var/www/<APP_NAME>, PM2 process name, and Nginx site file." \
    "2) REPO_URL: Must be SSH format (git@github.com:org/repo.git), NOT HTTPS, so Deploy Keys work non-interactively." \
    "3) APP_PORT: Internal port for Next.js (127.0.0.1:<PORT>). Keep ports unique per app on the same VPS (3000, 3001, 3002...)." \
    "4) GIT_BRANCH: Usually 'main'. Both initial clone and GitHub Actions pushes will track this exact branch." \
    "5) DOMAIN: Answer 'n' if you only have a Server IP right now; you can attach a domain + SSL later." \
    "6) SKIP_BASE: Answer 'n' on a fresh VPS; answer 'y' when adding a 2nd/3rd project to an already-configured VPS."

echo -e "  ${CYAN}${BOLD}[1/6] Project Name${NC} ${DIM}(folder /var/www/<name>, PM2 service & Nginx config)${NC}"
read -rp "      ▸ Enter project name (e.g., ariana-frontend): " APP_NAME
while [[ -z "$APP_NAME" ]]; do
    read -rp "      ▸ Name cannot be empty. Enter project name: " APP_NAME
done

echo -e "\n  ${CYAN}${BOLD}[2/6] GitHub SSH URL${NC} ${DIM}(GitHub Repo -> Code -> SSH tab)${NC}"
read -rp "      ▸ Enter repository SSH URL (e.g., git@github.com:user/repo.git): " REPO_URL
while [[ -z "$REPO_URL" ]]; do
    read -rp "      ▸ Repository URL is required: " REPO_URL
done

echo -e "\n  ${CYAN}${BOLD}[3/6] Internal Port${NC} ${DIM}(3000 for 1st app, 3001 for 2nd app, etc.)${NC}"
read -rp "      ▸ Enter Next.js port [default: 3000]: " APP_PORT
APP_PORT=${APP_PORT:-3000}

echo -e "\n  ${CYAN}${BOLD}[4/6] Git Branch${NC} ${DIM}(pushing to this branch triggers CI/CD deploy)${NC}"
read -rp "      ▸ Enter branch name [default: main]: " GIT_BRANCH
GIT_BRANCH=${GIT_BRANCH:-main}

echo -e "\n  ${CYAN}${BOLD}[5/6] Domain Name${NC} ${DIM}(answer 'n' to run via Server IP first)${NC}"
read -rp "      ▸ Do you have a domain pointed to this server? (y/n): " HAS_DOMAIN
DOMAIN=""
if [[ "$HAS_DOMAIN" =~ ^[Yy]$ ]]; then
    read -rp "      ▸ Enter domain without http/https (e.g., example.com): " DOMAIN
fi

echo -e "\n  ${CYAN}${BOLD}[6/6] Base Server Tools${NC} ${DIM}(answer 'n' on fresh VPS; 'y' for extra apps on same VPS)${NC}"
read -rp "      ▸ Are Nginx, Node.js, PM2 & Fail2Ban already installed? (y/n): " SKIP_BASE

if [[ "$DRY_RUN" == true ]]; then
    SERVER_IP="127.0.0.1"
else
    SERVER_IP=$(curl -s ifconfig.me || hostname -I | awk '{print $1}')
fi

echo -e "\n  ${BLUE}${BOLD}📋 Summary of Your Configuration:${NC}"
echo -e "     ${DIM}Project   :${NC} ${WHITE}${BOLD}${APP_NAME}${NC}"
echo -e "     ${DIM}Repo      :${NC} ${CYAN}${REPO_URL}${NC} ${DIM}(branch: ${GIT_BRANCH})${NC}"
echo -e "     ${DIM}Port      :${NC} ${YELLOW}${APP_PORT}${NC} ${DIM}(127.0.0.1:${APP_PORT})${NC}"
echo -e "     ${DIM}Target    :${NC} ${GREEN}${DOMAIN:-${SERVER_IP}}${NC}"

# ---------------------------------------------------------
# STEP 1 & 2: Base Server Setup & Security
# ---------------------------------------------------------
if [[ ! "$SKIP_BASE" =~ ^[Yy]$ ]]; then
    step_header "STEP 1 & 2 • Base Packages, Firewall, Node.js & PM2"
    step_guide "Prepares a fresh Ubuntu VPS once: system packages, firewall, brute-force protection, Node.js LTS, and PM2 log rotation." \
        "What runs: apt update/install (curl, git, nginx, ufw, fail2ban), UFW rules (OpenSSH + Nginx Full), Fail2Ban service." \
        "Node & PM2: installs NVM, latest LTS Node.js, global pm2, and pm2-logrotate (max 50MB per log, keep 7 files) so disk never fills up." \
        "Tip: OpenSSH is allowed BEFORE enabling UFW so you never lock yourself out of SSH." \
        "Manual verify: ufw status && node -v && pm2 -v"
    export DEBIAN_FRONTEND=noninteractive

    log_info "Updating package lists and installing base tools (curl, git, nginx, ufw, fail2ban)..."
    run_cmd "apt-get update -y"
    run_cmd "apt-get install -y curl git nginx ufw fail2ban"

    log_info "Enabling UFW firewall (OpenSSH + Nginx Full) and Fail2Ban..."
    run_cmd "ufw allow OpenSSH"
    run_cmd "ufw allow 'Nginx Full'"
    run_cmd "echo 'y' | ufw enable"
    run_cmd "systemctl enable --now fail2ban"
    log_success "UFW firewall and Fail2Ban are active."

    if [[ ! -d "$HOME/.nvm" ]]; then
        log_info "Installing NVM and latest Node.js LTS..."
        run_cmd "curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash"
    fi

    export NVM_DIR="$HOME/.nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"

    run_cmd "nvm install --lts"
    run_cmd "nvm use --lts"
    run_cmd "npm install -g pm2"

    run_cmd "pm2 install pm2-logrotate"
    run_cmd "pm2 set pm2-logrotate:max_size 50M"
    run_cmd "pm2 set pm2-logrotate:retain 7"
    log_success "Node.js, NPM, PM2, and log rotation (50MB / 7 files) are ready."
else
    export NVM_DIR="$HOME/.nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
    log_info "Skipped Step 1 & 2 (base tools already installed)."
fi

# ---------------------------------------------------------
# STEP 3: GitHub Deploy Key Setup
# ---------------------------------------------------------
step_header "STEP 3 • GitHub SSH Deploy Key"
step_guide "Creates an Ed25519 key pair per project (~/.ssh/id_<APP_NAME>) so this server can pull code securely." \
    "Why per-project keys: GitHub forbids reusing the same Deploy Key across two different repositories." \
    "What you do: Paste the printed PUBLIC key (.pub) into GitHub Repo -> Settings -> Deploy keys -> Add deploy key." \
    "Write access: Leave 'Allow write access' unchecked; pull-only access is safer for production servers." \
    "Manual verify: ssh -T -i ~/.ssh/id_${APP_NAME} git@github.com"
DEPLOY_KEY_PATH="$HOME/.ssh/id_${APP_NAME}"

if [[ "$DRY_RUN" == false ]]; then
    mkdir -p ~/.ssh
    chmod 700 ~/.ssh
    if [[ ! -f "$DEPLOY_KEY_PATH" ]]; then
        ssh-keygen -t ed25519 -f "$DEPLOY_KEY_PATH" -N "" -C "${APP_NAME}-deploy-key" >/dev/null
    fi

    action_box "Add Deploy Key to GitHub" \
        "1. Copy the entire public key below (starts with ssh-ed25519)." \
        "2. Go to GitHub Repository -> Settings -> Deploy keys -> Add deploy key." \
        "3. Give it a title (e.g., ${APP_NAME}-vps), paste the key, and click Add key."

    echo -e "\n${CYAN}──────────────────────────────────────────────────────────────────${NC}"
    cat "${DEPLOY_KEY_PATH}.pub"
    echo -e "${CYAN}──────────────────────────────────────────────────────────────────${NC}\n"

    while true; do
        read -rp "      ▸ Press Enter AFTER adding the deploy key to GitHub to test SSH..."
        ssh-keyscan -H github.com >> ~/.ssh/known_hosts 2>/dev/null
        if ssh -T -i "$DEPLOY_KEY_PATH" -o StrictHostKeyChecking=no git@github.com 2>&1 | grep -q "successfully authenticated"; then
            log_success "GitHub SSH authentication succeeded!"
            break
        else
            log_error "Authentication failed. Check that you pasted the full key into the right repository."
        fi
    done
else
    log_info "[DRY-RUN] Would generate ${DEPLOY_KEY_PATH}, pause for GitHub Deploy Key setup, and run ssh -T test."
fi

# ---------------------------------------------------------
# STEP 4: Clone, .env.production & Build
# ---------------------------------------------------------
step_header "STEP 4 • Clone Repository, .env.production & Build"
step_guide "Clones '${GIT_BRANCH}' into /var/www/${APP_NAME}, configures git to always use this Deploy Key, writes .env.production, and builds Next.js." \
    "Git key binding: Sets 'git config core.sshCommand' inside the repo so future 'git pull' commands use this key automatically." \
    "Env file (.env.production): Not tracked in Git; created here with chmod 600 (readable only by root). Finish input with a line containing ONLY: EOF" \
    "npm ci vs npm install: 'npm ci' installs exact versions from package-lock.json cleanly and predictably in production." \
    "Manual verify: ls -la /var/www/${APP_NAME}/.next/BUILD_ID"
APP_DIR="/var/www/${APP_NAME}"

if [[ "$DRY_RUN" == false ]]; then
    mkdir -p /var/www
    if [[ -d "$APP_DIR" ]]; then
        log_warn "Folder $APP_DIR already exists. Pulling latest changes..."
        cd "$APP_DIR"
        git config core.sshCommand "ssh -i ${DEPLOY_KEY_PATH}"
        git pull origin "$GIT_BRANCH"
    else
        log_info "Cloning repository (${GIT_BRANCH}) into ${APP_DIR}..."
        GIT_SSH_COMMAND="ssh -i ${DEPLOY_KEY_PATH}" git clone -b "$GIT_BRANCH" "$REPO_URL" "$APP_DIR"
        cd "$APP_DIR"
        git config core.sshCommand "ssh -i ${DEPLOY_KEY_PATH}"
    fi

    action_box "Enter Production Environment Variables (.env.production)" \
        "1. Paste all your NEXT_PUBLIC_* and server env variables below." \
        "2. Make sure there is a newline at the end, type EOF (uppercase), and press Enter."

    echo ""
    : > .env.production
    while IFS= read -r line; do
        [[ "$line" == "EOF" ]] && break
        echo "$line" >> .env.production
    done
    chmod 600 .env.production
    log_success "Saved .env.production with permissions 600."

    log_info "Installing dependencies (npm ci)..."
    npm ci

    log_info "Building Next.js production bundle (npm run build)..."
    npm run build

    if [[ -f ".next/BUILD_ID" ]]; then
        log_success "Build succeeded! BUILD_ID: $(cat .next/BUILD_ID)"
    else
        log_error "BUILD_ID not found. Build failed; aborting."
        exit 1
    fi
else
    log_info "[DRY-RUN] Would clone ${REPO_URL} -> ${APP_DIR}, read .env.production until EOF, and run npm ci && npm run build."
fi

# ---------------------------------------------------------
# STEP 5: Start Application with PM2
# ---------------------------------------------------------
step_header "STEP 5 • Start Application via PM2"
step_guide "Starts Next.js bound to 127.0.0.1:${APP_PORT} (loopback only, not directly exposed to the internet) and registers PM2 on boot." \
    "Why 127.0.0.1: All external traffic goes through Nginx + UFW; binding to localhost prevents bypassing Nginx." \
    "Reboot persistence: Runs 'pm2 startup' and 'pm2 save' so your app comes back automatically if the VPS reboots." \
    "Env updates later: If you edit .env.production later, run: pm2 restart ${APP_NAME} --update-env" \
    "Manual verify: pm2 status && curl -I http://127.0.0.1:${APP_PORT}"

if [[ "$DRY_RUN" == false ]]; then
    if pm2 describe "$APP_NAME" > /dev/null 2>&1; then
        log_info "Reloading existing PM2 process '${APP_NAME}'..."
        pm2 restart "$APP_NAME" --update-env
    else
        log_info "Starting PM2 process '${APP_NAME}' on 127.0.0.1:${APP_PORT}..."
        pm2 start npm --name "$APP_NAME" -- start -- -H 127.0.0.1 -p "$APP_PORT"
    fi

    pm2 startup systemd -u root --hp /root >/dev/null 2>&1 || true
    pm2 save
    sleep 3

    if curl -sI "http://127.0.0.1:${APP_PORT}" | grep -q "200 OK"; then
        log_success "Live on 127.0.0.1:${APP_PORT} (HTTP 200 OK)."
    else
        log_warn "No HTTP 200 OK yet. Inspect logs with: pm2 logs ${APP_NAME}"
    fi
else
    log_info "[DRY-RUN] Would start/restart PM2 app '${APP_NAME}' on 127.0.0.1:${APP_PORT}, save startup config, and curl localhost."
fi

# ---------------------------------------------------------
# STEP 6 & 7: Nginx Reverse Proxy & SSL
# ---------------------------------------------------------
step_header "STEP 6 • Nginx Reverse Proxy"
step_guide "Creates /etc/nginx/sites-available/${APP_NAME}, enables it in sites-enabled, removes default site, and tests syntax with nginx -t." \
    "No domain mode (server_name _): Serves the app directly on http://${SERVER_IP} (use for 1st app until you buy a domain)." \
    "Domain mode: Sets 'server_name ${DOMAIN} www.${DOMAIN};' so multiple domains/apps can share the same VPS cleanly." \
    "Key headers & limits: client_max_body_size 100M (for uploads), Upgrade/Connection (WebSockets/streaming), 300s proxy timeouts." \
    "Manual verify: nginx -t && curl -I http://${DOMAIN:-${SERVER_IP}}"
NGINX_CONF="/etc/nginx/sites-available/${APP_NAME}"

if [[ -n "$DOMAIN" ]]; then
    SERVER_NAME_LINE="server_name ${DOMAIN} www.${DOMAIN};"
    LISTEN_LINE="listen 80;"
else
    SERVER_NAME_LINE="server_name _;"
    LISTEN_LINE="listen 80 default_server;"
fi

if [[ "$DRY_RUN" == false ]]; then
    cat > "$NGINX_CONF" <<EOF
server {
    ${LISTEN_LINE}
    ${SERVER_NAME_LINE}

    client_max_body_size 100M;

    location / {
        proxy_pass http://127.0.0.1:${APP_PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;

        proxy_read_timeout 300;
        proxy_connect_timeout 300;
        proxy_send_timeout 300;
    }
}
EOF

    ln -sf "$NGINX_CONF" "/etc/nginx/sites-enabled/${APP_NAME}"
    rm -f /etc/nginx/sites-enabled/default
    nginx -t && systemctl restart nginx && systemctl enable nginx
    log_success "Nginx syntax valid and service restarted."
else
    log_info "[DRY-RUN] Would write ${NGINX_CONF} (${SERVER_NAME_LINE}) and restart Nginx."
fi

if [[ -n "$DOMAIN" ]]; then
    echo ""
    read -rp "      ▸ Are DNS A records (@ & www) for ${DOMAIN} pointing to ${SERVER_IP}? Install SSL now? (y/n): " INSTALL_SSL
    if [[ "$INSTALL_SSL" =~ ^[Yy]$ ]]; then
        step_header "STEP 7 • Free HTTPS SSL via Certbot"
        step_guide "Installs certbot + python3-certbot-nginx, issues a free Let's Encrypt TLS cert, configures HTTP->HTTPS redirect, and tests renewal." \
            "DNS requirement: Both '${DOMAIN}' and 'www.${DOMAIN}' A records must already resolve to ${SERVER_IP} before running Certbot." \
            "Auto-renewal: Runs 'certbot renew --dry-run' to confirm certificates will renew automatically before expiry." \
            "Manual verify: certbot renew --dry-run && curl -I https://${DOMAIN}"
        run_cmd "apt-get install -y certbot python3-certbot-nginx"
        run_cmd "certbot --nginx -d ${DOMAIN} -d www.${DOMAIN}"
        run_cmd "certbot renew --dry-run"
        log_success "HTTPS SSL enabled and auto-renewal verified!"
    fi
fi

# ---------------------------------------------------------
# STEP 8: CI/CD Setup (GitHub Actions)
# ---------------------------------------------------------
step_header "STEP 8 • Automated CI/CD (GitHub Actions)"
step_guide "Sets up SSH access for GitHub Actions and prints a ready-to-use .github/workflows/deploy.yml workflow." \
    "How it works: On every push to '${GIT_BRANCH}', job 1 runs 'npm ci' + 'npm run lint'; if it passes, job 2 SSHs into this VPS and deploys." \
    "Why 'npm prune --production' is AFTER 'npm run build': Next.js build needs devDependencies (like TypeScript/Tailwind); pruning happens after build." \
    "Why 'pm2 reload' + 'pm2 flush': Zero-downtime reload of the app and clears old log buffers cleanly." \
    "Manual verify: Push a commit to '${GIT_BRANCH}', check GitHub -> Actions tab, then run 'pm2 logs ${APP_NAME} --lines 20' on VPS."
read -rp "      ▸ Generate GitHub Actions SSH key and deploy.yml template? (y/n): " SETUP_CICD

if [[ "$SETUP_CICD" =~ ^[Yy]$ ]]; then
    GA_KEY_PATH="$HOME/.ssh/id_github_actions"
    if [[ "$DRY_RUN" == false ]]; then
        if [[ ! -f "$GA_KEY_PATH" ]]; then
            ssh-keygen -t ed25519 -f "$GA_KEY_PATH" -N "" -C "github-actions-deploy" >/dev/null
            cat "${GA_KEY_PATH}.pub" >> ~/.ssh/authorized_keys
            chmod 600 ~/.ssh/authorized_keys
        fi

        action_box "Add 4 Secrets to GitHub" \
            "Go to GitHub Repo -> Settings -> Secrets and variables -> Actions -> New repository secret" \
            "VPS_HOST     = ${SERVER_IP}" \
            "VPS_USERNAME = root" \
            "VPS_PORT     = 22" \
            "VPS_SSH_KEY  = Private key below (copy full block from -----BEGIN to -----END)"

        echo -e "\n${CYAN}──────────────────────────────────────────────────────────────────${NC}"
        cat "$GA_KEY_PATH"
        echo -e "${CYAN}──────────────────────────────────────────────────────────────────${NC}"
    else
        log_info "[DRY-RUN] Would generate ${GA_KEY_PATH} and append its public key to ~/.ssh/authorized_keys."
    fi

    action_box "Create .github/workflows/deploy.yml in Your Repository" \
        "Save the workflow below as .github/workflows/deploy.yml and push to '${GIT_BRANCH}'."

    echo -e "\n${MAGENTA}──────────────────────────────────────────────────────────────────${NC}"
    cat <<EOF
name: CI/CD Pipeline for ${APP_NAME}

on:
  push:
    branches:
      - ${GIT_BRANCH}

jobs:
  test:
    name: Check Code Quality
    runs-on: ubuntu-latest
    steps:
      - name: Checkout code
        uses: actions/checkout@v4
      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: 'lts/*'
      - name: Install dependencies
        run: npm ci
      - name: Run ESLint
        run: npm run lint

  deploy:
    name: Deploy to VPS
    needs: test
    runs-on: ubuntu-latest
    steps:
      - name: Deploy via SSH
        uses: appleboy/ssh-action@v1.0.3
        with:
          host: \${{ secrets.VPS_HOST }}
          username: \${{ secrets.VPS_USERNAME }}
          key: \${{ secrets.VPS_SSH_KEY }}
          port: \${{ secrets.VPS_PORT }}
          script_stop: true
          script: |
            export NVM_DIR="\$HOME/.nvm"
            [ -s "\$NVM_DIR/nvm.sh" ] && \\. "\$NVM_DIR/nvm.sh"

            cd ${APP_DIR}

            git reset --hard
            git pull origin ${GIT_BRANCH}

            npm ci
            npm run build
            npm prune --production

            pm2 reload ${APP_NAME}
            pm2 flush
EOF
    echo -e "${MAGENTA}──────────────────────────────────────────────────────────────────${NC}"
fi

# Final Summary Card
if [[ -n "$DOMAIN" ]]; then
    LIVE_URL="https://${DOMAIN}"
else
    LIVE_URL="http://${SERVER_IP}"
fi

echo -e "\n${GREEN}${BOLD}╔══════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}${BOLD}║${NC}  ${LIME}${BOLD}🎉 DEPLOYMENT COMPLETED SUCCESSFULLY!${NC}                           ${GREEN}${BOLD}║${NC}"
echo -e "${GREEN}${BOLD}╠══════════════════════════════════════════════════════════════════╣${NC}"
echo -e "${GREEN}${BOLD}║${NC}  ${WHITE}App Name :${NC} ${CYAN}${APP_NAME}${NC}"
echo -e "${GREEN}${BOLD}║${NC}  ${WHITE}Live URL :${NC} ${LIME}${BOLD}${LIVE_URL}${NC}"
echo -e "${GREEN}${BOLD}║${NC}  ${WHITE}App Path :${NC} ${DIM}${APP_DIR}${NC}"
echo -e "${GREEN}${BOLD}║${NC}  ${WHITE}Env Tip  :${NC} ${YELLOW}pm2 restart ${APP_NAME} --update-env${NC}"
echo -e "${GREEN}${BOLD}╚══════════════════════════════════════════════════════════════════╝${NC}\n"
