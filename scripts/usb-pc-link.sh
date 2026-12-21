#!/bin/bash
# USB debug link between the PC and the tablet over the USB-C cable.
#   sudo scripts/usb-pc-link.sh up     -> enable ssh root@192.168.7.2 + /dev/ttyACM0
#   sudo scripts/usb-pc-link.sh down   -> undo everything
# chmod on the serial port can be done by the owner-less commands below only
# when run as root; 'down' also needs sudo (ip addr/link are root operations).
# The tablet side is set up by the initramfs on every boot (gadget ncm + acm),
# so this only touches the PC.

set -e
IFACE=usb0
PC_IP=192.168.7.1/24
ACM=/dev/ttyACM0

case "${1:-}" in
up)
    # sudo required: adding an address and raising the link are root operations
    ip link set $IFACE up
    ip addr add $PC_IP dev $IFACE 2>/dev/null || true
    chmod 666 $ACM
    echo "ready: ssh root@192.168.7.2   and   $ACM open to all users"
    ;;
down)
    ip addr del $PC_IP dev $IFACE 2>/dev/null || true
    ip link set $IFACE down
    chmod 660 $ACM 2>/dev/null || true
    echo "link removed, $ACM back to root:dialout 660"
    ;;
*)
    echo "usage: $0 up|down" >&2
    exit 2
    ;;
esac
