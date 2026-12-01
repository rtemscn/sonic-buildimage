#!/bin/bash
#
# interfaces-render.sh - re-render the interface configuration files
# (/etc/network/interfaces, /etc/sysctl.d/90-dhcp6-systcl.conf and
# /etc/dhcp/dhclient.conf) from CONFIG_DB.
#
# Used by interfaces-config.sh at boot / service-restart time, and by
# 'config interface inband-dhcp enable|disable' for day-2 re-renders
# without disturbing the management interface.
#

# Check if ZTP DHCP policy has been installed
if [[ -e /etc/network/ifupdown2/policy.d/ztp_dhcp.json ]]; then
    # Obtain port operational state information
    redis-dump -d 0 -k "PORT_TABLE:Ethernet*"  -y > /tmp/ztp_port_data.json

    if [[ $? -ne 0 || ! -e /tmp/ztp_port_data.json || "$(cat /tmp/ztp_port_data.json)" = "" ]]; then
        echo "{}" > /tmp/ztp_port_data.json
    fi

    # Create an input file with ztp input information
    echo "{ \"PORT_DATA\" : $(cat /tmp/ztp_port_data.json) }" > \
          /tmp/ztp_input.json
else
    echo "{ \"ZTP_DHCP_DISABLED\" : \"true\" }" > /tmp/ztp_input.json
fi

# Create /e/n/i file for existing and active interfaces, dhcp6 sytcl.conf and dhclient.conf
CFGGEN_PARAMS=" \
    -d -j /tmp/ztp_input.json \
    -t /usr/share/sonic/templates/interfaces.j2,/etc/network/interfaces \
    -t /usr/share/sonic/templates/90-dhcp6-systcl.conf.j2,/etc/sysctl.d/90-dhcp6-systcl.conf \
    -t /usr/share/sonic/templates/dhclient.conf.j2,/etc/dhcp/dhclient.conf \
"

# On BMC/Switch-Host platforms, pass bmc.json and the role to sonic-cfggen
# so interfaces.j2 can render the BMC interface stanza with the correct IP.
#   switch_bmc=1  -> use bmc_addr  (BMC's own IP on the link)
#   switch_host=1 -> use bmc_if_addr (Switch-Host's IP on the BMC link)
PLATFORM=$(sonic-cfggen -d -v DEVICE_METADATA.localhost.platform 2>/dev/null)
PLATFORM_ENV_CONF="/usr/share/sonic/device/$PLATFORM/platform_env.conf"
IS_SWITCH_BMC=0
IS_SWITCH_HOST=0
if [[ -f "$PLATFORM_ENV_CONF" ]]; then
    grep -q '^switch_bmc=1'  "$PLATFORM_ENV_CONF" && IS_SWITCH_BMC=1
    grep -q '^switch_host=1' "$PLATFORM_ENV_CONF" && IS_SWITCH_HOST=1
fi
if [[ $IS_SWITCH_BMC -eq 1 || $IS_SWITCH_HOST -eq 1 ]]; then
    if [[ -f "/etc/sonic/bmc.json" ]]; then
        sonic-cfggen $CFGGEN_PARAMS -j /etc/sonic/bmc.json \
            -a "{\"IS_SWITCH_BMC\": $IS_SWITCH_BMC, \"IS_SWITCH_HOST\": $IS_SWITCH_HOST}"
    else
        sonic-cfggen $CFGGEN_PARAMS
    fi
else
    sonic-cfggen $CFGGEN_PARAMS
fi

# Clean-up created files
rm -f /tmp/ztp_input.json /tmp/ztp_port_data.json
