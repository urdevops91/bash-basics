#!/usr/bin/env bash
# ================================================
# Script Name: git-pull-restart.sh
# Description: A real "git pull and restart" deploy script
#
# Author: https://github.com/urdevops91/bash-basics
# Created: 2026-05-07
# Last MOdified: 2026-05-07
# Version: 0.1
#
# Usage: ./git-pull-restart.sh
#
# Options: none
# Dependencies: none
#
# License: MIT License
# =================================================
# For debugging and exit on error
set -euo pipefail # strict mode

# Variables
APP_DIR="/srv/myapp"
SERVICE="myapp"
BRANCH="${1:-main}" # Default to main, overide: ./git-pull-restart.sh staging

echo " --> Depolying $SERVICE on branch $BRANCH..."
cd "$APP_DIR"

git fetch --all --prune
git checkout "$BRANCH"

npm ci --omit=dev # Reproducible install, no devDeps
npm run build

sudo systemctl restart "$SERVICE"
sleep 2

if systemctl is-active --quiet "$SERVICE"; then
	echo "$SERVICE deployed successfully ($(git rev-parse --short HEAD))"
else
	echo "$SERVICE failed to start - rolling back"
	git reset --hard HEAD~1 && sudo systemctl restart "$SERVICE"
	exit
fi

