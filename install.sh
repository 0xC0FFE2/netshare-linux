#!/bin/bash

# Check if the script is run as root. If not, re-execute it with sudo.
if [ "$EUID" -ne 0 ]; then
    sudo "$0" "$@"
    exit
fi

echo "Installing packages..."
# Attempt to update package lists and install required packages (sstp-client, ppp, wget, curl, openssl)
# The installation uses a proxy and redirects errors to /dev/null.
apt -o Acquire::http::Proxy="http://192.168.49.1:8282" update 2>/dev/null
apt -o Acquire::http::Proxy="http://192.168.49.1:8282" install sstp-client ppp wget curl openssl -y 2>/dev/null || {
    # If the standard apt install fails (e.g., repository is unreachable),
    # attempt to download and install the required Debian packages directly via curl with the proxy.
    echo "Standard install failed. Attempting manual package download and install..."
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/s/sstp-client/libsstp-api-0_1.0.20-1+b2_armhf.deb
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/libe/libevent/libevent-2.1-7t64_2.1.12-stable-11_armhf.deb
    curl -x http://192.168.49.1:8282 -L -O http://deb.debian.org/debian/pool/main/s/sstp-client/sstp-client_1.0.20-1+b2_armhf.deb
    dpkg -i libevent-2.1-7t64_*.deb libsstp-api-0_*.deb sstp-client_*.deb
}

echo "Downloading certificate..."
# Download the PKCS#12 certificate file (.p12) from the server using the proxy.
curl -x http://192.168.49.1:8282 http://192.168.49.1:8181/netshare.p12 -o /tmp/netshare.p12 2>/dev/null

echo "Installing certificate..."
# Extract the client certificate from the P12 file and save it to /etc/ssl/certs.
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/certs/netshare.crt -nokeys -clcerts 2>/dev/null
# Extract the private key from the P12 file and save it to /etc/ssl/private.
openssl pkcs12 -in /tmp/netshare.p12 -passin pass:123456 -out /etc/ssl/private/netshare.key -nocerts -nodes 2>/dev/null

echo "Configuring VPN connection..."
# Create the pppd peer configuration file for the SSTP VPN.
cat > /etc/ppp/peers/NetShare <<'EOF'
remotename NetShare
linkname NetShare
ipparam NetShare
# Command to execute sstpc: uses the server's cert, saves server route, disables launching pppd, and specifies user/pass.
pty "sstpc --cert-warn --save-server-route --nolaunchpppd --user def --password 0000 192.168.49.1:8383"
name def
usepeerdns
require-pap
refuse-eap
refuse-chap
refuse-mschap
refuse-mschap-v2
noauth
replacedefaultroute
noccp
EOF

# Add the PAP authentication entry (username 'def', password '0000') to /etc/ppp/pap-secrets if it doesn't exist.
grep -q "^def NetShare 0000" /etc/ppp/pap-secrets || echo "def NetShare 0000 *" >> /etc/ppp/pap-secrets

echo "Configuring DNS..."
# Overwrite /etc/resolv.conf to use Google (8.8.8.8) and Cloudflare (1.1.1.1) DNS servers.
echo -e "nameserver 8.8.8.8\nnameserver 1.1.1.1" > /etc/resolv.conf

echo "Connecting VPN..."
# Start the PPP daemon to establish the VPN connection in the background.
pppd call NetShare &
# Wait 5 seconds for the connection to establish.
sleep 5

echo "Configuring routing..."
# Delete the existing default route via the wlan0 interface (the local network gateway).
ip route del default via 192.168.49.1 dev wlan0 2>/dev/null
# Add a new default route via the VPN tunnel (ppp0 interface) to route all traffic through the VPN.
ip route add default via 192.168.113.1 dev ppp0 2>/dev/null

echo "Complete! VPN is connected"
# Display the network details of the ppp0 interface to confirm connection and IP.
ip addr show ppp0
