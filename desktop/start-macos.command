#!/bin/bash
cd "$(dirname "$0")"
if ! command -v node >/dev/null 2>&1; then
  echo "[ERROR] Node.js 18+ not found. Please install from https://nodejs.org"
  exit 1
fi
echo "Starting S2C Go Desktop Companion..."
node server.js
