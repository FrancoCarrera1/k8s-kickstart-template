#!/bin/bash

# ==============================================================================
# Script Name: install_ansible.sh
# Description: Detects OS and installs Ansible and its dependencies.
# Supported OS: Debian/Ubuntu (apt), RHEL/CentOS/Fedora (yum/dnf)
# ==============================================================================

# Ensure the script is run as root
if [[ $EUID -ne 0 ]]; then
   echo "Error: This script must be run as root (use sudo)."
   exit 1
fi

echo "Starting Ansible installation process..."

# 1. Detect the OS by reading /etc/os-release (standard way) or /etc/*release
# We use 'grep' to find keywords in the release files.
OS_TYPE="unknown"

if grep -qi "ubuntu" /etc/*release; then
    OS_TYPE="debian"
elif grep -qi "debian" /etc/*release; then
    OS_TYPE="debian"
elif grep -qi "centos" /etc/*release || grep -qi "rhel" /etc/*release; then
    OS_TYPE="redhat"
elif grep -qi "fedora" /etc/*release; then
    OS_TYPE="redhat"
elif grep -qi "amazon" /etc/*release; then
    OS_TYPE="redhat" # Amazon Linux uses yum
fi

echo "Detected OS Type: $OS_TYPE"

# 2. Installation Logic
case "$OS_TYPE" in
    "debian")
        echo "Configuring APT package manager..."
        apt-get update -y
        
        echo "Installing dependencies: python3, python3-pip, software-properties-common..."
        apt-get install -y python3 python3-pip software-properties-common
        
        echo "Installing Ansible..."
        # On Ubuntu/Debian, it's often safer to use pip to get the latest version
        pip3 install --upgrade pip
        pip3 install ansible
        ;;

    "redhat")
        # Determine if we should use dnf or yum
        if command -v dnf &> /dev/null; then
            PKG_MANAGER="dnf"
        else
            PKG_MANAGER="yum"
        fi
        
        echo "Configuring $PKG_MANAGER package manager..."
        $PKG_MANAGER update -y
        
        echo "Installing dependencies: python3, python3-pip, epel-release..."
        # EPEL is required for Ansible on RHEL/CentOS
        $PKG_MANAGER install -y epel-release
        $PKG_MANAGER install -y python3 python3-pip
        
        echo "Installing Ansible..."
        $PKG_MANAGER install -y ansible
        ;;

    *)
        echo "Error: Unsupported Operating System. This script only supports Debian, Ubuntu, CentOS, RHEL, or Fedora."
        exit 1
        ;;
esac

# 3. Verification
echo "------------------------------------------"
echo "Installation process completed."

if command -v ansible &> /dev/null; then
    echo "Success! Ansible version $(ansible --version | head -n 1) is installed."
else
    # Check if it was installed via pip but not in PATH
    if command -v ansible3 &> /dev/null; then
        echo "Success! Ansible3 is installed."
    else
        echo "Warning: Ansible installation failed or is not in your PATH."
        exit 1
    fi
fi
echo "------------------------------------------"