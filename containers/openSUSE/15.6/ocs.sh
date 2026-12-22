#!/bin/sh
#
# Improved Open Cluster Scheduler Installation Script
# Works across Linux distributions
# 
# Usage:
#   curl -s <script_url> | sh                    # Installs default version
#   curl -s <script_url> | OCS_VERSION=9.0.6 sh  # Installs specific version
#   OCS_PACKAGE_DIR=/path/to/packages ./ocs.sh   # Uses pre-downloaded packages
#   OCS_DOWNLOAD_SOURCE=clusterscheduler ./ocs.sh # Downloads all versions from open.clusterscheduler.io
#   OCS_MUNGE=true ./ocs.sh                      # Installs with MUNGE authentication (9.1.0 and later)
#   OCS_MUNGE=false OCS_TLS=false ./ocs.sh       # Installs 9.1.7 or later without MUNGE and TLS
#   OCS_SLURM_SHIM=true ./ocs.sh                 # Also installs the latest slurm-shim (sbatch, srun, ...)
#

set -e  # Exit on error
#set -u  # Treat unset variables as errors

# Default version - can be overridden by environment variable
OCS_VERSION="${OCS_VERSION:-9.1.9}"

# Since 9.1.6 packages are published on open.clusterscheduler.io. Older
# versions keep their classic hpc-gridware.com links; set
# OCS_DOWNLOAD_SOURCE=clusterscheduler to download them from
# open.clusterscheduler.io as well.
OCS_DOWNLOAD_SOURCE="${OCS_DOWNLOAD_SOURCE:-}"

# Install with MUNGE authentication (inst_sge -munge, OCS 9.1.0 and later)
# and TLS encryption (inst_sge -tls, OCS 9.1.7 and later). munged and
# OpenSSL 3 are installed by this script if needed. Both are on by default
# since 9.1.7 and off for older versions (see main).
OCS_MUNGE="${OCS_MUNGE:-}"
OCS_TLS="${OCS_TLS:-}"

# Install the latest slurm-shim release, which provides the Slurm commands
# (sbatch, srun, squeue, ...) on top of OCS. SLURM_SHIM_VERSION pins a release
# (e.g. v0.9.1).
OCS_SLURM_SHIM="${OCS_SLURM_SHIM:-false}"
SLURM_SHIM_VERSION="${SLURM_SHIM_VERSION:-latest}"

echo "Starting Open Cluster Scheduler installation (version: $OCS_VERSION)..."

# Function to check hostname resolution
check_hostname_resolution() {
    local hostname=$(hostname)
    local resolved_ip=""

    echo "Checking hostname resolution for: $hostname"

    # Try getent first
    if command -v getent > /dev/null 2>&1; then
        resolved_ip=$(getent hosts "$hostname" 2>/dev/null | awk '{ print $1 }' | head -n 1)
    fi

    # Fallback to parsing /etc/hosts if getent didn't work
    if [ -z "$resolved_ip" ] && [ -f /etc/hosts ]; then
        resolved_ip=$(grep -E "^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+[[:space:]]" /etc/hosts | grep -w "$hostname" | awk '{ print $1 }' | head -n 1)
    fi

    # Check if we got a resolution
    if [ -z "$resolved_ip" ]; then
        echo "ERROR: Unable to resolve hostname '$hostname'" >&2
        echo "Please ensure your hostname is properly configured in /etc/hosts" >&2
        exit 1
    fi

    # Check if it resolves to loopback
    if [ "$resolved_ip" = "127.0.0.1" ] || [ "$resolved_ip" = "127.0.1.1" ]; then
        echo "ERROR: Hostname '$hostname' resolves to loopback address ($resolved_ip)" >&2
        echo "Open Cluster Scheduler requires hostname to resolve to a network IP address," >&2
        echo "not 127.0.0.1 or localhost." >&2
        echo "" >&2
        echo "Please update /etc/hosts to map '$hostname' to your actual IP address" >&2
        echo "(e.g., 10.x.x.x or 192.168.x.x or a public IP)." >&2
        exit 1
    fi

    echo "OK: Hostname resolves to $resolved_ip"
}

# Function to build a download URL on open.clusterscheduler.io
# The site hosts all versions under a stable naming scheme
get_clusterscheduler_url() {
    local version="$1"
    local arch="$2"

    case "$arch" in
        "lx-amd64"|"lx-arm64"|"ulx-amd64")
            echo "https://open.clusterscheduler.io/download/ocs-$version/ocs-$version-bin-$arch.tar.gz"
            ;;
        "doc"|"common")
            echo "https://open.clusterscheduler.io/download/ocs-$version/ocs-$version-$arch.tar.gz"
            ;;
        *)
            echo ""
            ;;
    esac
}

# Function to get download URLs based on version
get_download_urls() {
    local version="$1"
    local arch="$2"  # lx-amd64, lx-arm64, ulx-amd64

    # open.clusterscheduler.io mirrors all versions, not just 9.1.6 and newer
    if [ "$OCS_DOWNLOAD_SOURCE" = "clusterscheduler" ]; then
        get_clusterscheduler_url "$version" "$arch"
        return
    fi

    case "$version" in
        "9.0.5")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/10529/?tmstv=1745334305"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/10535/?tmstv=1745334305"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/10543/?tmstv=1745334305"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/10541/?tmstv=1745334305"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.6")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/10646/?tmstv=1749092703"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/10648/?tmstv=1749092703"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/10652/?tmstv=1749092703"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/10656/?tmstv=1749092703"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/10654/?tmstv=1749092703"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.7")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/10802/?tmstv=1751900704"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/10804/?tmstv=1751900704"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/10808/?tmstv=1751900704"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/10818/?tmstv=1751900704"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/10816/?tmstv=1751900704"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.8")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11126/?tmstv=1756559953"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11128/?tmstv=1756559954"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11132/?tmstv=1756559954"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11140/?tmstv=1756559954"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11138/?tmstv=1756559954"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.9")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11419/?tmstv=1763537222"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11421/?tmstv=1763537222"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11425/?tmstv=1763537222"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11433/?tmstv=1763537222"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11431/?tmstv=1763537222"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.10")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11543/?tmstv=1765743707"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11546/?tmstv=1765743707"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11550/?tmstv=1765743707"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11558/?tmstv=1765743707"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11556/?tmstv=1765743707"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.11")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11782/?tmstv=1773039540"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11784/?tmstv=1773039540"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11788/?tmstv=1773039540"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11796/?tmstv=1773039540"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11794/?tmstv=1773039540"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.12")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11948/?tmstv=1776666481"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11950/?tmstv=1776666481"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11954/?tmstv=1776666481"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11962/?tmstv=1776666481"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11960/?tmstv=1776666481"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.0")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11892/?tmstv=1774075397"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11894/?tmstv=1774075397"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11898/?tmstv=1774075397"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11907/?tmstv=1774075397"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11905/?tmstv=1774075397"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.1")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/11984/?tmstv=1777878816"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/11986/?tmstv=1777878816"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/11990/?tmstv=1777878816"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/11998/?tmstv=1777878816"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/11996/?tmstv=1777878816"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.2")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/12040/?tmstv=1783067034"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/12042/?tmstv=1783067034"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/12046/?tmstv=1783067034"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/12054/?tmstv=1783067034"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/12052/?tmstv=1783067034"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.3")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/12155/?tmstv=1783067032"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/12157/?tmstv=1783067032"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/12161/?tmstv=1783067032"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/12169/?tmstv=1783067032"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/12167/?tmstv=1783067032"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.4")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/12208/?tmstv=1785922282"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/12210/?tmstv=1785922282"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/12214/?tmstv=1785922282"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/12222/?tmstv=1785922282"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/12220/?tmstv=1785922282"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.1.5")
            case "$arch" in
                "lx-amd64")
                    echo "https://hpc-gridware.com/download/12288/?tmstv=1787859353"
                    ;;
                "lx-arm64")
                    echo "https://hpc-gridware.com/download/12290/?tmstv=1787859353"
                    ;;
                "ulx-amd64")
                    echo "https://hpc-gridware.com/download/12294/?tmstv=1787859353"
                    ;;
                "doc")
                    echo "https://hpc-gridware.com/download/12302/?tmstv=1787859353"
                    ;;
                "common")
                    echo "https://hpc-gridware.com/download/12300/?tmstv=1787859353"
                    ;;
                *)
                    echo ""
                    ;;
            esac
            ;;
        "9.0.13"|"9.0.14"|"9.0.15"|"9.1.6"|"9.1.7"|"9.1.8"|"9.1.9")
            get_clusterscheduler_url "$version" "$arch"
            ;;
        *)
            echo "ERROR: Unsupported OCS version: $version" >&2
            echo "Supported versions: 9.0.5, 9.0.6, 9.0.7, 9.0.8, 9.0.9, 9.0.10, 9.0.11, 9.0.12, 9.0.13, 9.0.14, 9.0.15, 9.1.0, 9.1.1, 9.1.2, 9.1.3, 9.1.4, 9.1.5, 9.1.6, 9.1.7, 9.1.8, 9.1.9" >&2
            exit 1
            ;;
    esac
}

# Function to check for pre-downloaded packages in specified directory
check_predownloaded_packages() {
    local package_dir="$1"
    local version="$2"
    local sys_arch="$3"
    
    if [ ! -d "$package_dir" ]; then
        echo "ERROR: Specified package directory does not exist: $package_dir" >&2
        exit 1
    fi
    
    # Check for required packages with both ocs and gcs prefixes
    local binary_found=0
    local common_found=0
    local doc_found=0
    
    # Check binary package (architecture specific)
    for prefix in "ocs" "gcs"; do
        local binary_file="${prefix}-${version}-bin-${sys_arch}.tar.gz"
        if [ -f "${package_dir}/${binary_file}" ]; then
            echo "Found binary package: $binary_file"
            binary_found=1
            break
        fi
    done
    
    # Check common package
    for prefix in "ocs" "gcs"; do
        local common_file="${prefix}-${version}-common.tar.gz"
        if [ -f "${package_dir}/${common_file}" ]; then
            echo "Found common package: $common_file"
            common_found=1
            break
        fi
    done
    
    # Check doc package
    for prefix in "ocs" "gcs"; do
        local doc_file="${prefix}-${version}-doc.tar.gz"
        if [ -f "${package_dir}/${doc_file}" ]; then
            echo "Found doc package: $doc_file"
            doc_found=1
            break
        fi
    done
    
    # Verify all required packages are present
    if [ $binary_found -eq 0 ]; then
        echo "ERROR: Binary package not found for architecture $sys_arch in $package_dir" >&2
        echo "Expected: ocs-${version}-bin-${sys_arch}.tar.gz or gcs-${version}-bin-${sys_arch}.tar.gz" >&2
        exit 1
    fi
    
    if [ $common_found -eq 0 ]; then
        echo "ERROR: Common package not found in $package_dir" >&2
        echo "Expected: ocs-${version}-common.tar.gz or gcs-${version}-common.tar.gz" >&2
        exit 1
    fi
    
    if [ $doc_found -eq 0 ]; then
        echo "ERROR: Doc package not found in $package_dir" >&2
        echo "Expected: ocs-${version}-doc.tar.gz or gcs-${version}-doc.tar.gz" >&2
        exit 1
    fi
    
    echo "All required packages found in $package_dir"
}

# Function to copy pre-downloaded packages to download directory
copy_predownloaded_files() {
    local package_dir="$1"
    local version="$2"
    local sys_arch="$3"
    local download_dir="$4"
    
    echo "Using pre-downloaded packages from: $package_dir"
    
    # Copy binary package
    for prefix in "ocs" "gcs"; do
        local binary_file="${prefix}-${version}-bin-${sys_arch}.tar.gz"
        if [ -f "${package_dir}/${binary_file}" ]; then
            echo "  Copying $binary_file..."
            cp "${package_dir}/${binary_file}" "$download_dir/"
            break
        fi
    done
    
    # Copy common package
    for prefix in "ocs" "gcs"; do
        local common_file="${prefix}-${version}-common.tar.gz"
        if [ -f "${package_dir}/${common_file}" ]; then
            echo "  Copying $common_file..."
            cp "${package_dir}/${common_file}" "$download_dir/"
            break
        fi
    done
    
    # Copy doc package
    for prefix in "ocs" "gcs"; do
        local doc_file="${prefix}-${version}-doc.tar.gz"
        if [ -f "${package_dir}/${doc_file}" ]; then
            echo "  Copying $doc_file..."
            cp "${package_dir}/${doc_file}" "$download_dir/"
            break
        fi
    done
}

# Function to detect system architecture
detect_architecture() {
    local arch=$(uname -m)
    local os_release=""
    
    # Check if it's an old Linux system (like CentOS 7)
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        if [ "$ID" = "centos" ] && [ "${VERSION_ID%%.*}" -le 7 ]; then
            echo "ulx-amd64"
            return
        fi
        # Add more old Linux checks here if needed
    fi
    
    # Map architecture
    case "$arch" in
        x86_64)
            echo "lx-amd64"
            ;;
        aarch64|arm64)
            echo "lx-arm64"
            ;;
        *)
            echo "ERROR: Unsupported architecture: $arch" >&2
            exit 1
            ;;
    esac
}

# Function to install packages based on the package manager
install_packages() {
    local packages="git tar binutils sudo make wget bash"
    local epel_installed=0
    
    if command -v apt &> /dev/null; then
        echo "Detected apt package manager"
        sudo apt update
        sudo apt install -y $packages
        
        # On Ubuntu, the package names are libtirpc3 and libtirpc-dev
        echo "Installing libtirpc packages..."
        sudo apt install -y libtirpc3 libtirpc-dev
    elif command -v dnf &> /dev/null; then
        echo "Detected dnf package manager"
        
        # First install dnf-plugins-core if not already installed
        if ! rpm -q dnf-plugins-core &> /dev/null; then
            echo "Installing dnf-plugins-core for repository management..."
            sudo dnf install -y dnf-plugins-core
        fi
        
        # Try to install packages directly first
        sudo dnf install -y $packages
        
        echo "Enabling CRB/CodeReady repo for development packages..."
        source /etc/os-release
        if [ "${ID}" = "ol" ] && [[ "${VERSION_ID}" == 9* ]]; then
            sudo dnf config-manager --set-enabled ol9_codeready_builder
        else
            sudo dnf config-manager --set-enabled crb || sudo dnf config-manager --set-enabled powertools || true
        fi
        
        # Install libtirpc and libtirpc-devel directly from the repository
        echo "Installing libtirpc from repository..."
        sudo dnf install -y libtirpc libtirpc-devel
        
        # Try to install screen, if it fails, add EPEL repo
        if ! sudo dnf install -y screen; then
            echo "Screen package not found in default repositories, adding EPEL..."
            
            # Install EPEL repository
            if sudo dnf install -y epel-release; then
                echo "EPEL repository installed successfully"
                epel_installed=1
            else
                echo "WARNING: Failed to install EPEL repository"
            fi
            
            # Try to install screen again if EPEL was installed
            if [ $epel_installed -eq 1 ]; then
                if ! sudo dnf install -y screen; then
                    echo "WARNING: Screen package not available even with EPEL. Continuing without screen..."
                fi
            fi
        fi
    elif command -v yum &> /dev/null; then
        echo "Detected yum package manager"
        sudo yum install -y $packages
        
        # Enable optional repositories
        echo "Enabling required repositories..."
        sudo yum install -y yum-utils
        sudo yum-config-manager --enable powertools || sudo yum-config-manager --enable crb || true
        
        # Install libtirpc directly
        sudo yum install -y libtirpc libtirpc-devel
        
        # Try to install screen, if it fails, add EPEL repo
        if ! sudo yum install -y screen; then
            echo "Screen package not found in default repositories, adding EPEL..."
            
            # Install EPEL repository
            if sudo yum install -y epel-release; then
                echo "EPEL repository installed successfully"
                epel_installed=1
            else
                echo "WARNING: Failed to install EPEL repository"
            fi
            
            # Try to install screen again if EPEL was installed
            if [ $epel_installed -eq 1 ]; then
                if ! sudo yum install -y screen; then
                    echo "WARNING: Screen package not available even with EPEL. Continuing without screen..."
                fi
            fi
        fi
    elif command -v pacman &> /dev/null; then
        echo "Detected pacman package manager"
        sudo pacman -Sy --noconfirm $packages screen libtirpc
    elif command -v zypper &> /dev/null; then
        echo "Detected zypper package manager"
        # Detect distribution and version
        if [ -f /etc/os-release ]; then
          . /etc/os-release
          DISTID=$ID
          DISTVERSION=${VERSION_ID%%.*}
        else
          echo "ERROR: Cannot detect SUSE distribution version."
          exit 1
        fi

        # Default package list
        packages="git tar binutils sudo make wget bash screen libtirpc libtirpc-devel"

        if [ "$DISTID" = "sles" ]; then
          echo "Detected SUSE Linux Enterprise Server $DISTVERSION"
          # Register Desktop Applications module FIRST
          sudo SUSEConnect -p sle-module-desktop-applications/${VERSION_ID}/x86_64 || \
            sudo SUSEConnect -p sle-module-desktop-applications/15/x86_64
          # Register Development Tools module
          sudo SUSEConnect -p sle-module-development-tools/${VERSION_ID}/x86_64 || \
            sudo SUSEConnect -p sle-module-development-tools/15/x86_64
          packages="git-core tar binutils sudo make wget bash screen libtirpc3 libtirpc-devel which"
        elif [ "$DISTID" = "opensuse-leap" ]; then
          echo "Detected openSUSE Leap $DISTVERSION"
          # On openSUSE, package names are as expected
          packages="git tar binutils sudo make wget bash screen libtirpc3 libtirpc-devel which"
        else
          echo "WARNING: Unknown SUSE variant; attempting with default package names."
        fi

        # Install packages with zypper
        sudo zypper install -y --no-recommends $packages

        # Check for errors if critical packages are missing
        if ! rpm -q libtirpc-devel > /dev/null; then
          echo "ERROR: libtirpc-devel could not be installed."
          exit 1
        fi
        if ! command -v git &>/dev/null; then
          echo "ERROR: git could not be installed."
          exit 1
        fi
    else
        echo "ERROR: Unsupported package manager. Please install the following packages manually:"
        echo "$packages screen libtirpc libtirpc-devel"
        exit 1
    fi
}

# Setup directories
setup_directories() {
    echo "Setting up installation directories..."
    # No need to create download directory here as we re-create it in download_files
    sudo mkdir -p /opt/ocs
}

# Download installation files
download_files() {
    echo "Preparing Open Cluster Scheduler $OCS_VERSION files..."
    
    # Detect system architecture
    local sys_arch=$(detect_architecture)
    echo "Detected system architecture: $sys_arch"
    
    # Use the local directory for downloads
    local download_dir="./ocs_downloads"
    
    # Clean up existing downloads
    echo "Cleaning up existing downloads..."
    rm -rf "$download_dir"
    mkdir -p "$download_dir"
    
    # Check if OCS_PACKAGE_DIR is set for pre-downloaded packages
    if [ -n "${OCS_PACKAGE_DIR:-}" ]; then
        echo "OCS_PACKAGE_DIR is set: $OCS_PACKAGE_DIR"
        check_predownloaded_packages "$OCS_PACKAGE_DIR" "$OCS_VERSION" "$sys_arch"
        copy_predownloaded_files "$OCS_PACKAGE_DIR" "$OCS_VERSION" "$sys_arch" "$download_dir"
        echo "Pre-downloaded packages copied successfully"
    else
        echo "Downloading Open Cluster Scheduler $OCS_VERSION files..."
        cd "$download_dir"
        download_from_web "$OCS_VERSION" "$sys_arch"
        cd ..
    fi
    
    # Extract files to installation directory
    echo "Extracting files to installation directory..."
    cd "$download_dir"
    for file in *.tar.gz; do
        if [ -f "$file" ]; then
            echo "  Extracting $file..."
            sudo tar xpf "$file" -C /opt/ocs/
        fi
    done

    cd - > /dev/null

    # Accept newer Linux kernels in the arch detection script. Upstream only
    # whitelists kernels up to 6.*; newer kernels (e.g. 7.x used by OrbStack)
    # are reported as UNSUPPORTED-* and daemon startup fails with
    # "can't determine path to Cluster Scheduler utility binaries".
    if [ -f /opt/ocs/util/arch ]; then
        sudo sed -i 's/2\.4\.\*|2\.6\.\*|3\.\*|4\.\*|5\.\*|6\.\*)/2.4.*|2.6.*|[3-9].*)/' /opt/ocs/util/arch
    fi
}

# Function to download files from web
download_from_web() {
    local version="$1"
    local sys_arch="$2"
    
    # Download architecture-specific binary package
    local bin_url=$(get_download_urls "$version" "$sys_arch")
    if [ -n "$bin_url" ] && [ "$bin_url" != "https://hpc-gridware.com/download/XXXXX/?tmstv=XXXXXXXXXX" ]; then
        echo "Downloading $sys_arch binary package..."
        wget -q --show-progress -k --content-disposition "$bin_url"
    else
        echo "ERROR: No valid URL for $sys_arch binary package for version $version"
        exit 1
    fi
    
    # For ARM64 systems with version 9.0.6+, also check if lx-arm64 is available
    if [ "$sys_arch" = "lx-amd64" ] && [ "$version" != "9.0.5" ]; then
        local arm64_url=$(get_download_urls "$version" "lx-arm64")
        if [ -n "$arm64_url" ] && [ "$arm64_url" != "https://hpc-gridware.com/download/XXXXX/?tmstv=XXXXXXXXXX" ]; then
            echo "Note: ARM64 binary is also available for this version"
        fi
    fi
    
    # Download common packages
    for pkg in "doc" "common"; do
        local url=$(get_download_urls "$version" "$pkg")
        if [ -n "$url" ] && [ "$url" != "https://hpc-gridware.com/download/XXXXX/?tmstv=XXXXXXXXXX" ]; then
            echo "Downloading $pkg package..."
            wget -q --show-progress -k --content-disposition "$url"
        else
            echo "ERROR: No valid URL for $pkg package for version $version"
            exit 1
        fi
    done
}

# Check whether munged answers on this host
munge_is_running() {
    munge -n 2>/dev/null | unmunge >/dev/null 2>&1
}

# Install, key and start munged. inst_sge -munge needs a running munged, and
# all daemons and client commands of the cluster authenticate through it.
setup_munge() {
    echo "Setting up MUNGE authentication..."

    if [ ! -x /usr/sbin/munged ]; then
        echo "Installing munge..."
        if command -v apt >/dev/null 2>&1; then
            sudo apt install -y munge libmunge2
        elif command -v dnf >/dev/null 2>&1; then
            sudo dnf install -y munge munge-libs
        elif command -v yum >/dev/null 2>&1; then
            sudo yum install -y munge munge-libs
        elif command -v zypper >/dev/null 2>&1; then
            sudo zypper install -y --no-recommends munge libmunge2
        elif command -v pacman >/dev/null 2>&1; then
            sudo pacman -S --noconfirm munge
        else
            echo "ERROR: Unsupported package manager. Please install munge manually."
            exit 1
        fi
    fi

    # An existing key is never replaced: on a multi-host cluster the
    # administrator distributes one key to all hosts.
    if ! sudo test -f /etc/munge/munge.key; then
        echo "Creating MUNGE key /etc/munge/munge.key..."
        # Written to a private temporary file and renamed, so an aborted
        # run never leaves a readable or half-written key behind
        sudo sh -c 'umask 077
dd if=/dev/urandom bs=1 count=1024 of=/etc/munge/munge.key.new 2>/dev/null &&
chown munge:munge /etc/munge/munge.key.new &&
chmod 0400 /etc/munge/munge.key.new &&
mv /etc/munge/munge.key.new /etc/munge/munge.key'
    fi

    if ! munge_is_running; then
        echo "Starting munged..."
        if [ "$(ps -p 1 -o comm=)" = "systemd" ]; then
            sudo systemctl enable --now munge || true
        else
            # No systemd as init (e.g. containers): start munged directly.
            # tmpfiles does not run there, so /run/munge may be missing.
            sudo mkdir -p /run/munge
            sudo chown munge:munge /run/munge
            sudo chmod 755 /run/munge
            sudo runuser -u munge -- /usr/sbin/munged || true
        fi
    fi

    if ! munge_is_running; then
        echo "ERROR: munged is not working. Check the key /etc/munge/munge.key"
        echo "       and the log /var/log/munge/munged.log"
        exit 1
    fi
    echo "MUNGE is up and running."
}

# OCS loads libssl.so.3 at runtime; OpenSSL is not shipped with OCS
openssl3_is_installed() {
    PATH="$PATH:/sbin:/usr/sbin" ldconfig -p 2>/dev/null | grep -q 'libssl\.so\.3 '
}

# Install OpenSSL 3, which TLS encryption needs on every host of the cluster
setup_openssl() {
    if openssl3_is_installed; then
        return 0
    fi

    echo "Installing OpenSSL 3 for TLS encryption..."
    if command -v apt >/dev/null 2>&1; then
        sudo apt install -y libssl3
    elif command -v dnf >/dev/null 2>&1; then
        # EL9 and later ship OpenSSL 3 as openssl-libs, EL8 as openssl3-libs
        sudo dnf install -y openssl-libs
        openssl3_is_installed || sudo dnf install -y openssl3-libs || true
    elif command -v yum >/dev/null 2>&1; then
        sudo yum install -y openssl-libs
    elif command -v zypper >/dev/null 2>&1; then
        sudo zypper install -y --no-recommends libopenssl3
    elif command -v pacman >/dev/null 2>&1; then
        sudo pacman -S --noconfirm openssl
    fi

    if ! openssl3_is_installed; then
        echo "ERROR: OpenSSL 3 (libssl.so.3) not found. Install it, or install"
        echo "       without TLS encryption: OCS_TLS=false $0"
        exit 1
    fi
}

# Install the slurm-shim release with its own installer, which verifies the
# checksum, unpacks to $SGE_ROOT/slurm-shim and configures the cluster. A
# failure only costs the Slurm commands, so it does not fail the installation.
install_slurm_shim() {
    local release_url="https://github.com/hpc-gridware/slurm-shim/releases/download/$SLURM_SHIM_VERSION"
    if [ "$SLURM_SHIM_VERSION" = "latest" ]; then
        release_url="https://github.com/hpc-gridware/slurm-shim/releases/latest/download"
    fi
    local retry_cmd="curl -fsSL $release_url/install.sh | SLURM_SHIM_VERSION=$SLURM_SHIM_VERSION sh"

    echo "Installing slurm-shim (Slurm commands for Open Cluster Scheduler)..."
    case "$OCS_VERSION" in
        9.0.*|9.1.0|9.1.1|9.1.2|9.1.3|9.1.4)
            echo "WARNING: slurm-shim needs OCS 9.1.5 or later for full functionality."
            ;;
    esac

    if ! command -v curl > /dev/null 2>&1; then
        echo "WARNING: slurm-shim not installed: its installer needs curl."
        echo "         Install curl, then run as root: $retry_cmd"
        return 0
    fi

    # Bounded, so an unreachable GitHub cannot hang the installation. sudo
    # resets the environment, so the version is passed explicitly.
    local installer_dir
    installer_dir=$(mktemp -d)
    if curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 \
            -o "$installer_dir/install.sh" "$release_url/install.sh" &&
        sudo timeout 600 env SLURM_SHIM_VERSION="$SLURM_SHIM_VERSION" \
            sh -c ". ${MOUNT_DIR}/default/common/settings.sh && sh $installer_dir/install.sh"; then
        rm -rf "$installer_dir"
    else
        rm -rf "$installer_dir"
        echo "WARNING: slurm-shim installation failed, OCS itself is installed."
        echo "         Retry as root with the OCS environment: $retry_cmd"
        return 0
    fi

    # Recommended by slurm-shim: lets execd remove the srun clients of a job
    # whose hosts became unreachable. Added to existing execd_params.
    sudo sh -c "set -e
. ${MOUNT_DIR}/default/common/settings.sh
conf=\$(mktemp -d)/global
qconf -sconf global > \$conf
if ! grep -q 'ENABLE_ADDGRP_KILL' \$conf; then
    if grep -qi '^execd_params *none\$' \$conf; then
        sed -i 's/^execd_params .*/execd_params ENABLE_ADDGRP_KILL=TRUE/' \$conf
    else
        sed -i 's/^execd_params .*/&,ENABLE_ADDGRP_KILL=TRUE/' \$conf
    fi
    qconf -Mconf \$conf
fi
rm -rf \$(dirname \$conf)" || echo "WARNING: cannot set execd_params ENABLE_ADDGRP_KILL=TRUE"

    echo "slurm-shim installed: sbatch, srun, squeue, sinfo, sacct, ... in ${MOUNT_DIR}/slurm-shim/bin"
}

# Create autoinstall template
create_autoinstall_template() {
    local hostname=$(hostname)
    local template_file="$(pwd)/autoinstall.template"

    # Check if OCS_EXEC_HOSTS is set for multi-node configuration
    # Expected format: "host1 host2 host3"
    local exec_hosts="${OCS_EXEC_HOSTS:-$hostname}"
    local admin_hosts="${OCS_ADMIN_HOSTS:-$exec_hosts}"
    local submit_hosts="${OCS_SUBMIT_HOSTS:-$exec_hosts}"

    echo "Creating installation template with:"
    echo "  Admin hosts: $admin_hosts"
    echo "  Submit hosts: $submit_hosts"
    echo "  Execution hosts: $exec_hosts"

    cat > "$template_file" << EOF
SGE_ROOT="/opt/ocs"
SGE_QMASTER_PORT="6444"
SGE_EXECD_PORT="6445"
SGE_ENABLE_SMF="false"
SGE_CLUSTER_NAME="p6444"
CELL_NAME="default"
ADMIN_USER="root"
QMASTER_SPOOL_DIR="/opt/ocs/default/spool/master"
EXECD_SPOOL_DIR="/opt/ocs/default/spool/execd"
GID_RANGE="20000-20200"
SPOOLING_METHOD="classic"
DB_SPOOLING_DIR="/opt/ocs/default/spool/bdb"
PAR_EXECD_INST_COUNT="20"
ADMIN_HOST_LIST="$admin_hosts"
SUBMIT_HOST_LIST="$submit_hosts"
EXEC_HOST_LIST="$exec_hosts"
EXECD_SPOOL_DIR_LOCAL=""
HOSTNAME_RESOLVING="true"
SHELL_NAME="ssh"
COPY_COMMAND="scp"
DEFAULT_DOMAIN="none"
ADMIN_MAIL="none"
ADD_TO_RC="true"
SET_FILE_PERMS="true"
RESCHEDULE_JOBS="wait"
SCHEDD_CONF="3"
SHADOW_HOST=""
EXEC_HOST_LIST_RM=""
REMOVE_RC="false"
CSP_RECREATE="true"
CSP_COPY_CERTS="false"
CSP_COUNTRY_CODE="DE"
CSP_STATE="Germany"
CSP_LOCATION="Building"
CSP_ORGA="Organisation"
CSP_ORGA_UNIT="Organisation_unit"
CSP_MAIL_ADDRESS="name@yourdomain.com"
EOF
}

# Install Open Cluster Scheduler
install_ocs() {
    echo "Installing Open Cluster Scheduler..."
    export MOUNT_DIR="/opt/ocs"
    export LD_LIBRARY_PATH=""
    local template_file="$(pwd)/autoinstall.template"
    local tmp_template_host="$(pwd)/template_host"
    local current_user=$(whoami)
    local tmp_config_script="/tmp/ocs_config_$$.sh"
    
    # Check if already installed
    if [ -d ${MOUNT_DIR}/default/common ]; then
        echo "Open Cluster Scheduler seems to be already installed!"
        echo "Starting Open Cluster Scheduler daemons."
        if grep -q '^security_mode.*munge' ${MOUNT_DIR}/default/common/bootstrap 2>/dev/null; then
            setup_munge
        fi
        ${MOUNT_DIR}/default/common/sgemaster
        ${MOUNT_DIR}/default/common/sgeexecd
        return 0
    fi
    
    echo "Open Cluster Scheduler is not yet installed in ${MOUNT_DIR}. Starting installation."
    
    # Copy autoinstall template
    sudo cp "$template_file" "${MOUNT_DIR}/"
    
    # Fix filestat issue with Linux namespaces
    cd "${MOUNT_DIR}"
    local sys_arch=$(./util/arch)
    sudo rm -f ./utilbin/${sys_arch}/filestat
    sudo sh -c "echo '#!/bin/sh' > ./utilbin/${sys_arch}/filestat"
    sudo sh -c "echo 'echo root' >> ./utilbin/${sys_arch}/filestat"
    sudo chmod +x ./utilbin/${sys_arch}/filestat
    
    # Install qmaster and execd
    local hostname=$(hostname)
    
    # Create template_host in the current directory first, then copy to installation dir
    sed "s:docker:${hostname}:g" "$template_file" > "$tmp_template_host"
    sudo cp "$tmp_template_host" "${MOUNT_DIR}/template_host"
    
    # Run the installation
    cd "${MOUNT_DIR}"
    # On more recent distros the rc directory is missing. Installing rc scripts, switching
    # to systemd later.
    # Rocky 9
    sudo mkdir -p /etc/rc.d/rc3.d/
    # openSUSE Leap 15.6
    sudo mkdir -p /etc/rc.d/init.d/
    local security_options=""
    if [ "$OCS_MUNGE" = "true" ]; then
        security_options="-munge"
        # In auto mode inst_sge checks munge with "systemctl status
        # munge.service" whenever a systemctl binary exists. That fails when
        # systemd is not PID 1 (containers), even with munged running, and
        # aborts the installation. Run the check only on hosts booted with
        # systemd, using the same test as util/arch_variables. setup_munge
        # has already verified munged with a real munge round trip.
        sudo sed -i 's/^\( *\)type systemctl >\/dev\/null 2>&1$/\1[ "$(ps -p 1 -o comm=)" = "systemd" ]/' \
            ./util/install_modules/inst_common.sh
        if ! grep -q 'ps -p 1 -o comm=' ./util/install_modules/inst_common.sh; then
            echo "WARNING: cannot patch the munge pre-check in inst_common.sh;"
            echo "         without systemd as init inst_sge -munge may abort."
        fi
    fi
    if [ "$OCS_TLS" = "true" ]; then
        security_options="$security_options -tls"
    fi
    # shellcheck disable=SC2086 # empty or several options
    sudo ./inst_sge $security_options -m -x -auto ./template_host

    # Configure environment
    if [ -f "${MOUNT_DIR}/default/common/settings.sh" ]; then
        # Use . instead of source for POSIX compatibility
        . "${MOUNT_DIR}/default/common/settings.sh"
        
        # Create a temporary shell script to run with sudo
        cat > "$tmp_config_script" << EOL
#!/bin/sh
# Source the settings file to set up the environment
. ${MOUNT_DIR}/default/common/settings.sh
# Enable root to submit jobs
qconf -sconf | sed -e 's:100:0:g' > ${MOUNT_DIR}/global
qconf -Mconf ${MOUNT_DIR}/global
# Allow 10 single-core jobs to be processed at once per node
qconf -rattr queue slots 10 all.q
# Make current user a manager
echo "Adding current user (${current_user}) as a manager..."
qconf -am "${current_user}"
# Add settings to root's bashrc
if ! grep -q "${MOUNT_DIR}/default/common/settings.sh" /root/.bashrc; then
    echo ". ${MOUNT_DIR}/default/common/settings.sh" >> /root/.bashrc
fi
EOL

        # Make the script executable
        chmod +x "$tmp_config_script"
        
        # Run the configuration script with sudo
        echo "Running OCS configuration..."
        sudo "$tmp_config_script"
        
        # Add settings to current user's bashrc if not already there
        if ! grep -q "${MOUNT_DIR}/default/common/settings.sh" "$HOME/.bashrc"; then
            echo "" >> "$HOME/.bashrc"
            echo "# Open Cluster Scheduler settings" >> "$HOME/.bashrc"
            echo ". ${MOUNT_DIR}/default/common/settings.sh" >> "$HOME/.bashrc"
        fi
        
        # Clean up temporary script
        rm -f "$tmp_config_script"
    else
        echo "ERROR: Installation failed. Could not find settings.sh"
        exit 1
    fi
    
    # Clean up temporary files
    rm -f "$tmp_template_host"
    
    echo "Open Cluster Scheduler $OCS_VERSION installation completed successfully!"
    echo "Current user ($current_user) has been added as a manager"
    echo "Open Cluster Scheduler environment has been added to your ~/.bashrc"
    echo "Please run: source ~/.bashrc or start a new terminal to use Open Cluster Scheduler (qhost, qstat, qsub, ...)"
}

# Main execution
main() {
    # Display version information
    echo "================================"
    echo "Open Cluster Scheduler Installer"
    echo "Version to install: $OCS_VERSION"
    echo "================================"
    echo ""

    # Check hostname resolution before proceeding
    check_hostname_resolution
    echo ""

    # Validate version before proceeding
    case "$OCS_VERSION" in
        "9.0.5"|"9.0.6"|"9.0.7"|"9.0.8"|"9.0.9"|"9.0.10"|"9.0.11"|"9.0.12"|"9.0.13"|"9.0.14"|"9.0.15"|"9.1.0"|"9.1.1"|"9.1.2"|"9.1.3"|"9.1.4"|"9.1.5"|"9.1.6"|"9.1.7"|"9.1.8"|"9.1.9")
            # Supported versions
            ;;
        *)
            echo "ERROR: Unsupported version: $OCS_VERSION"
            echo "Supported versions: 9.0.5, 9.0.6, 9.0.7, 9.0.8, 9.0.9, 9.0.10, 9.0.11, 9.0.12, 9.0.13, 9.0.14, 9.0.15, 9.1.0, 9.1.1, 9.1.2, 9.1.3, 9.1.4, 9.1.5, 9.1.6, 9.1.7, 9.1.8, 9.1.9"
            echo "Usage: OCS_VERSION=9.0.6 $0"
            exit 1
            ;;
    esac

    # MUNGE and TLS are the default since 9.1.7
    case "$OCS_VERSION" in
        9.0.*|9.1.[0-6])
            OCS_MUNGE="${OCS_MUNGE:-false}"
            OCS_TLS="${OCS_TLS:-false}"
            ;;
        *)
            OCS_MUNGE="${OCS_MUNGE:-true}"
            OCS_TLS="${OCS_TLS:-true}"
            ;;
    esac

    if [ "$OCS_TLS" = "true" ]; then
        case "$OCS_VERSION" in
            9.0.*|9.1.[0-6])
                echo "WARNING: TLS encryption needs OCS 9.1.7 or later."
                echo "         Installing $OCS_VERSION without TLS."
                OCS_TLS="false"
                ;;
        esac
    fi
    if [ "$OCS_TLS" = "true" ] && [ "$(detect_architecture)" = "ulx-amd64" ]; then
        echo "WARNING: TLS encryption is not supported on ulx-amd64."
        echo "         Installing without TLS."
        OCS_TLS="false"
    fi

    if [ "$OCS_MUNGE" = "true" ]; then
        case "$OCS_VERSION" in
            9.0.*)
                echo "WARNING: MUNGE authentication needs OCS 9.1.0 or later."
                echo "         Installing $OCS_VERSION without MUNGE."
                OCS_MUNGE="false"
                ;;
        esac
    fi

    install_packages
    # An existing installation decides itself (install_ocs checks bootstrap)
    if [ "$OCS_MUNGE" = "true" ] && [ ! -d /opt/ocs/default/common ]; then
        setup_munge
    fi
    if [ "$OCS_TLS" = "true" ] && [ ! -d /opt/ocs/default/common ]; then
        setup_openssl
    fi
    setup_directories
    download_files
    create_autoinstall_template
    install_ocs
    if [ "$OCS_SLURM_SHIM" = "true" ]; then
        install_slurm_shim
    fi
}

# Run the script
main

exit 0
