#!/bin/bash
# FileBrowser Quantum Update Script for Amazon Linux (Fedora-based)
# Run with: sudo bash update-filebrowser.sh

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== FileBrowser Quantum Update Script ===${NC}"
echo "Started at: $(date)"

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo -e "${RED}Please run as root (use sudo)${NC}"
    exit 1
fi

# Step 1: Stop the service if it exists
echo -e "\n${YELLOW}Step 1: Stopping FileBrowser service...${NC}"
if systemctl is-active --quiet filebrowser; then
    systemctl stop filebrowser
    echo "Service stopped successfully"
else
    echo "FileBrowser service is not running"
fi

# Step 2: Backup current installation
echo -e "\n${YELLOW}Step 2: Creating backups...${NC}"
BACKUP_DIR="/root/filebrowser-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p $BACKUP_DIR

# Backup binary
if [ -f /usr/local/bin/filebrowser ]; then
    cp /usr/local/bin/filebrowser $BACKUP_DIR/filebrowser.backup
    echo "Binary backed up to $BACKUP_DIR/filebrowser.backup"
fi

# Backup configuration and database
if [ -d /opt/filebrowser ]; then
    cp -r /opt/filebrowser $BACKUP_DIR/
    echo "Configuration backed up to $BACKUP_DIR/filebrowser/"
fi

# Also check common database locations
for db in /usr/local/bin/filebrowser.db /root/filebrowser.db /etc/filebrowser.db; do
    if [ -f "$db" ]; then
        cp "$db" $BACKUP_DIR/
        echo "Database backed up from $db"
    fi
done

# Step 3: Download latest ARM64 binary
echo -e "\n${YELLOW}Step 3: Downloading latest ARM64 binary...${NC}"
cd /tmp

# Get the latest version number from GitHub API
echo "Fetching latest version info..."
LATEST_VERSION=$(curl -s https://api.github.com/repos/gtsteffaniak/filebrowser/releases/latest | grep -o '"tag_name": "[^"]*"' | cut -d'"' -f4)

if [ -z "$LATEST_VERSION" ]; then
    echo -e "${RED}Failed to get latest version, using 'latest' tag${NC}"
    DOWNLOAD_URL="https://github.com/gtsteffaniak/filebrowser/releases/download/latest/linux-arm64-filebrowser"
else
    echo -e "Latest version: ${GREEN}$LATEST_VERSION${NC}"
    DOWNLOAD_URL="https://github.com/gtsteffaniak/filebrowser/releases/download/$LATEST_VERSION/linux-arm64-filebrowser"
fi

echo "Downloading from: $DOWNLOAD_URL"
wget -O filebrowser-new "$DOWNLOAD_URL"

if [ $? -ne 0 ]; then
    echo -e "${RED}Download failed!${NC}"
    exit 1
fi

# Step 4: Make it executable
echo -e "\n${YELLOW}Step 4: Making binary executable...${NC}"
chmod +x filebrowser-new

# Step 5: Install FFmpeg (optional but recommended)
echo -e "\n${YELLOW}Step 5: Checking/Installing FFmpeg...${NC}"
if ! command -v ffmpeg &> /dev/null; then
    echo "FFmpeg not found. Installing for Amazon Linux/Fedora..."
    dnf install -y ffmpeg || yum install -y ffmpeg || echo -e "${YELLOW}FFmpeg installation skipped - install manually if needed${NC}"
else
    echo "FFmpeg is already installed"
fi

# Step 6: Replace the binary
echo -e "\n${YELLOW}Step 6: Replacing FileBrowser binary...${NC}"
if [ -f /usr/local/bin/filebrowser ]; then
    mv /usr/local/bin/filebrowser /usr/local/bin/filebrowser.old
    echo "Old binary renamed to /usr/local/bin/filebrowser.old"
fi

mv /tmp/filebrowser-new /usr/local/bin/filebrowser
chmod +x /usr/local/bin/filebrowser
echo "New binary installed to /usr/local/bin/filebrowser"

# Step 7: Ensure proper directory structure (as per docs)
echo -e "\n${YELLOW}Step 7: Setting up directory structure...${NC}"
if [ ! -d /opt/filebrowser ]; then
    mkdir -p /opt/filebrowser
    echo "Created /opt/filebrowser directory"
fi

# Create filebrowser user if it doesn't exist
if ! id -u filebrowser &>/dev/null; then
    useradd -r -s /bin/false filebrowser
    echo "Created filebrowser system user"
fi

# Set proper ownership
chown -R filebrowser:filebrowser /opt/filebrowser 2>/dev/null || echo "Note: /opt/filebrowser owner not changed"

# Step 8: Create/update systemd service if it doesn't exist
echo -e "\n${YELLOW}Step 8: Checking systemd service...${NC}"
if [ ! -f /etc/systemd/system/filebrowser.service ]; then
    echo "Creating systemd service file..."
    cat > /etc/systemd/system/filebrowser.service << 'EOF'
[Unit]
Description=FileBrowser Quantum
After=network.target

[Service]
Type=simple
User=filebrowser
WorkingDirectory=/opt/filebrowser
ExecStart=/usr/local/bin/filebrowser -c /opt/filebrowser/config.yaml
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    echo "Service file created at /etc/systemd/system/filebrowser.service"
    systemctl daemon-reload
else
    echo "Service file already exists"
fi

# Step 9: Check if config exists, if not create sample
echo -e "\n${YELLOW}Step 9: Checking configuration...${NC}"
if [ ! -f /opt/filebrowser/config.yaml ] && [ ! -f /opt/filebrowser/filebrowser.db ]; then
    echo "No configuration found. Creating sample config..."
    cat > /opt/filebrowser/config.yaml << 'EOF'
server:
  port: 8080
  sources:
    - path: "/home/user/files"
      config:
        defaultEnabled: true
auth:
  adminUsername: admin
EOF
    chown filebrowser:filebrowser /opt/filebrowser/config.yaml
    echo -e "${YELLOW}Sample config created. Edit /opt/filebrowser/config.yaml with your settings!${NC}"
    echo -e "${YELLOW}Default login: admin / admin (change immediately!)${NC}"
fi

# Step 10: Start the service
echo -e "\n${YELLOW}Step 10: Starting FileBrowser service...${NC}"
systemctl enable filebrowser
systemctl start filebrowser

# Wait a moment for service to start
sleep 3

# Step 11: Check status
echo -e "\n${YELLOW}Step 11: Checking service status...${NC}"
if systemctl is-active --quiet filebrowser; then
    echo -e "${GREEN}✓ FileBrowser is running successfully!${NC}"
    systemctl status filebrowser --no-pager
else
    echo -e "${RED}✗ FileBrowser failed to start. Checking logs...${NC}"
    journalctl -u filebrowser -n 20 --no-pager
fi

# Step 12: Version check
echo -e "\n${YELLOW}Step 12: Installed version:${NC}"
/usr/local/bin/filebrowser version

echo -e "\n${GREEN}=== Update Complete ===${NC}"
echo "Backup saved to: $BACKUP_DIR"
echo "Old binary renamed to: /usr/local/bin/filebrowser.old"
echo ""
echo -e "${YELLOW}Next steps:${NC}"
echo "1. Verify your config file: /opt/filebrowser/config.yaml"
echo "2. If you had a custom database location, move it to /opt/filebrowser/filebrowser.db"
