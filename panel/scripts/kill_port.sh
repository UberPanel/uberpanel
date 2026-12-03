#!/bin/bash

# Ensure the script is run with root/sudo privileges
if [ "$EUID" -ne 0 ]; then
  echo "[-] Error: Please run this script with sudo or as root."
  exit 1
fi

# Use provided arguments as ports, or default to 80 and 443 if none are given
if [ $# -gt 0 ]; then
  PORTS=("$@")
else
  PORTS=(80 443)
fi

echo "[*] Target port(s): ${PORTS[*]}"
echo "-----------------------------------"

for PORT in "${PORTS[@]}"; do
  echo "[*] Checking port $PORT..."
  
  # Find PIDs using the port (works with both lsof and fuser)
  if command -v lsof &> /dev/null; then
    PIDS=$(lsof -t -i :$PORT)
  elif command -v fuser &> /dev/null; then
    PIDS=$(fuser $PORT/tcp 2>/dev/null)
  else
    echo "[-] Error: Neither 'lsof' nor 'fuser' is installed. Cannot check ports."
    exit 1
  fi

  if [ -z "$PIDS" ]; then
    echo "[+] No process found running on port $PORT."
  else
    echo "[!] Found process(es) on port $PORT: $PIDS"
    echo "[*] Terminating process(es)..."
    
    # Kill the processes gracefully first (-15), then forcefully if needed (-9)
    kill -15 $PIDS 2>/dev/null
    sleep 1
    kill -9 $PIDS 2>/dev/null
    
    echo "[+] Port $PORT has been freed."
  fi
  echo "-----------------------------------"
done

echo "[+] Done!"