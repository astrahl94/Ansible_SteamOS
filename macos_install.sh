#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${SCRIPT_DIR}"
REQUIREMENTS_FILE="${SCRIPT_DIR}/requirements.yml"
if [[ ! -f "${REQUIREMENTS_FILE}" ]]; then
    REQUIREMENTS_FILE="$(cd "${SCRIPT_DIR}/.." && pwd)/requirements.yml"
fi
VENV_DIR="${PROJECT_DIR}/.venv"
ANSIBLE_BIN="${VENV_DIR}/bin"

log() {
    printf "\n\033[1;34m[INFO]\033[0m %s\n" "$1"
}

success() {
    printf "\033[1;32m[ OK ]\033[0m %s\n" "$1"
}

error() {
    printf "\033[1;31m[ERROR]\033[0m %s\n" "$1" >&2
    exit 1
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# --------------------------------------------------
# 1. Check macOS
# --------------------------------------------------

[[ "$(uname -s)" == "Darwin" ]] || error "This script is intended for macOS."

log "Detecting macOS architecture..."

ARCH="$(uname -m)"

if [[ "$ARCH" == "arm64" ]]; then
    BREW_PREFIX="/opt/homebrew"
else
    BREW_PREFIX="/usr/local"
fi

success "Architecture detected: ${ARCH}"

# --------------------------------------------------
# 2. Install Homebrew
# --------------------------------------------------

if ! command_exists brew; then
    log "Installing Homebrew..."

    NONINTERACTIVE=1 /bin/bash -c \
        "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

if [[ -x "${BREW_PREFIX}/bin/brew" ]]; then
    eval "$("${BREW_PREFIX}/bin/brew" shellenv)"
elif command_exists brew; then
    eval "$(brew shellenv)"
else
    error "Homebrew installation failed."
fi

success "Homebrew available: $(brew --version | head -n 1)"

# --------------------------------------------------
# 3. Install Python
# --------------------------------------------------

if ! brew list --versions python >/dev/null 2>&1; then
    log "Installing Python 3..."
    brew install python
else
    success "Python already installed through Homebrew."
fi

# --------------------------------------------------
# 4. Install Ansible in the project
# --------------------------------------------------

if [[ ! -x "${VENV_DIR}/bin/python" ]]; then
    log "Creating project-local Python environment..."
    python3 -m venv "${VENV_DIR}"
fi

log "Installing Ansible in the project environment..."
"${ANSIBLE_BIN}/python" -m pip install --upgrade pip ansible

[[ -f "${REQUIREMENTS_FILE}" ]] || error "Ansible requirements file not found: ${REQUIREMENTS_FILE}"
log "Installing Ansible Galaxy dependencies from ${REQUIREMENTS_FILE}..."
ANSIBLE_COLLECTIONS_DIR="${PROJECT_DIR}/.ansible/collections"
"${ANSIBLE_BIN}/ansible-galaxy" collection install -r "${REQUIREMENTS_FILE}" \
    -p "${ANSIBLE_COLLECTIONS_DIR}"

success "Ansible installation completed."

# --------------------------------------------------
# 5. Verify installation
# --------------------------------------------------

log "Checking installed components..."

for binary in python3; do
    command_exists "$binary" || error "$binary not found."
    printf "%-20s %s\n" "$binary" "$(command -v "$binary")"
done

for binary in ansible ansible-playbook ansible-galaxy; do
    [[ -x "${ANSIBLE_BIN}/${binary}" ]] || error "${binary} not found in ${VENV_DIR}."
    printf "%-20s %s\n" "$binary" "${ANSIBLE_BIN}/${binary}"
done

"${ANSIBLE_BIN}/ansible" --version | head -n 2
python3 --version

# --------------------------------------------------
# 6. SSH agent information
# --------------------------------------------------

log "Checking SSH configuration..."

if [[ -d "${HOME}/.ssh" ]]; then
    chmod 700 "${HOME}/.ssh"
fi

if command_exists ssh-add; then
    ssh-add -l || true
fi

# --------------------------------------------------
# 7. Final summary
# --------------------------------------------------

printf "\n"
printf "============================================\n"
printf "       ANSIBLE INSTALLATION COMPLETE\n"
printf "============================================\n"
printf "\n"

printf "Project directory: %s\n" "${PROJECT_DIR}"
printf "Ansible version:   %s\n" "$("${ANSIBLE_BIN}/ansible" --version | head -n 1)"
printf "\n"

printf "Next steps:\n"
printf "  cd %s\n" "${PROJECT_DIR}"
printf "  ANSIBLE_CONFIG=\"\$PWD/ansible.cfg\" .venv/bin/ansible steamos -m ping\n"
printf "\n"

success "Ansible is ready. See README.md to configure the consoles."
