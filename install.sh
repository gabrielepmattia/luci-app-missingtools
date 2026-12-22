#!/bin/sh
# Install (or remove) missingtools and luci-app-missingtools from this checkout on
# a router over ssh, without building packages. Usage:
#   ./install.sh [root@host]
#   ./install.sh [root@host] --uninstall
# The host defaults to $MISSINGTOOLS_HOST, then root@192.168.1.1.
# An existing /etc/config/missingtools is never overwritten.

set -eu

HOST=${MISSINGTOOLS_HOST:-root@192.168.1.1}
UNINSTALL=0
for arg in "$@"; do
	case "$arg" in
	--uninstall) UNINSTALL=1 ;;
	-h|--help) sed -n '2,7p' "$0"; exit 0 ;;
	*) HOST=$arg ;;
	esac
done

TOP=$(cd "$(dirname "$0")" && pwd)
BACKEND=$TOP/missingtools/files
LUCI=$TOP/luci-app-missingtools

remote() {
	ssh "$HOST" "$@"
}

# put LOCAL REMOTE MODE: copy one file through ssh, creating the directory
put() {
	echo "  $2"
	remote "mkdir -p '${2%/*}' && cat > '$2' && chmod $3 '$2'" < "$1"
}

# put_glob LOCAL_DIR PATTERN REMOTE_DIR MODE
put_glob() {
	for f in "$1"/$2; do
		[ -f "$f" ] || continue
		put "$f" "$3/${f##*/}" "$4"
	done
}

# list_glob LOCAL_DIR PATTERN REMOTE_DIR: remote paths matching the local files
list_glob() {
	for f in "$1"/$2; do
		[ -f "$f" ] && echo "$3/${f##*/}"
	done
}

if [ "$UNINSTALL" = 1 ]; then
	echo "Removing missingtools from $HOST (config and data are kept)"
	remote '[ -x /etc/init.d/missingtools ] && { /etc/init.d/missingtools stop; /etc/init.d/missingtools disable; }; true'
	files="/usr/share/missingtools/missingtoolsd.uc /usr/share/missingtools/wifi.uc /usr/share/missingtools/missingtools.default"
	files="$files /etc/uci-defaults/90-missingtools-migrate /etc/init.d/missingtools /lib/upgrade/keep.d/missingtools"
	files="$files $(list_glob "$LUCI/htdocs/luci-static/resources/view/missingtools" '*.js' /www/luci-static/resources/view/missingtools)"
	files="$files $(list_glob "$LUCI/htdocs/luci-static/resources/missingtools" '*.js' /www/luci-static/resources/missingtools)"
	files="$files $(list_glob "$LUCI/root/usr/share/luci/menu.d" '*.json' /usr/share/luci/menu.d)"
	files="$files $(list_glob "$LUCI/root/usr/share/rpcd/acl.d" '*.json' /usr/share/rpcd/acl.d)"
	remote "rm -f $files /usr/lib/lua/luci/i18n/missingtools.*.lmo; rmdir /usr/share/missingtools /www/luci-static/resources/view/missingtools /www/luci-static/resources/missingtools 2>/dev/null; true"
else
	echo "Installing on $HOST"
	put "$BACKEND/missingtoolsd.uc" /usr/share/missingtools/missingtoolsd.uc 0755
	put "$BACKEND/wifi.uc" /usr/share/missingtools/wifi.uc 0644
	put "$BACKEND/missingtools.init" /etc/init.d/missingtools 0755
	put "$BACKEND/missingtools.keep" /lib/upgrade/keep.d/missingtools 0644
	# settings and history of linequality, the former name; before the default config,
	# which the migration would otherwise have to tell apart from the user's
	put "$BACKEND/missingtools.config" /usr/share/missingtools/missingtools.default 0600
	put "$BACKEND/missingtools.migrate" /etc/uci-defaults/90-missingtools-migrate 0755
	remote 'sh /etc/uci-defaults/90-missingtools-migrate && rm -f /etc/uci-defaults/90-missingtools-migrate'
	# program files of linequality; its data in /etc/linequality stays
	remote '[ -e /etc/config/linequality ] || rm -rf /usr/share/linequality /etc/init.d/linequality \
		/lib/upgrade/keep.d/linequality /www/luci-static/resources/view/linequality \
		/usr/share/luci/menu.d/luci-app-linequality.json /usr/share/rpcd/acl.d/luci-app-linequality.json \
		/usr/lib/lua/luci/i18n/linequality.*.lmo'
	if remote '[ -e /etc/config/missingtools ]'; then
		echo "  /etc/config/missingtools exists, left untouched"
	else
		put "$BACKEND/missingtools.config" /etc/config/missingtools 0644
	fi
	put_glob "$LUCI/htdocs/luci-static/resources/view/missingtools" '*.js' /www/luci-static/resources/view/missingtools 0644
	put_glob "$LUCI/htdocs/luci-static/resources/missingtools" '*.js' /www/luci-static/resources/missingtools 0644
	put_glob "$LUCI/root/usr/share/luci/menu.d" '*.json' /usr/share/luci/menu.d 0644
	put_glob "$LUCI/root/usr/share/rpcd/acl.d" '*.json' /usr/share/rpcd/acl.d 0644
	# translations: LuCI's po2lmo if installed, otherwise the Python port
	PO2LMO=${PO2LMO:-$(command -v po2lmo || true)}
	if [ -z "$PO2LMO" ] && command -v python3 >/dev/null; then
		PO2LMO=$TOP/scripts/po2lmo.py
	fi
	if [ -n "$PO2LMO" ]; then
		for po in "$LUCI"/po/*/missingtools.po; do
			lang=${po%/*}
			lang=${lang##*/}
			lmo=$(mktemp)
			"$PO2LMO" "$po" "$lmo"
			put "$lmo" "/usr/lib/lua/luci/i18n/missingtools.$lang.lmo" 0644
			rm -f "$lmo"
		done
	fi
	remote '/etc/init.d/missingtools enable; /etc/init.d/missingtools restart'
fi

remote '/etc/init.d/rpcd reload; rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache'
echo "Done"
