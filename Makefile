CONFIG_DIR := $(HOME)/.config/mac-diskspace-guard

install: install-config
	mkdir -p ~/bin ~/Library/LaunchAgents ~/Library/Logs
	cp diskspace_guard.sh ~/bin/
	chmod +x ~/bin/diskspace_guard.sh
	sed "s|\$${HOME}|$(HOME)|g" com.craig.diskspace-guard.plist > ~/Library/LaunchAgents/com.craig.diskspace-guard.plist
	domain="gui/$$(id -u)"; \
	plist="$$HOME/Library/LaunchAgents/com.craig.diskspace-guard.plist"; \
	launchctl bootout "$$domain" "$$plist" || true; \
	ok=0; \
	for _ in 1 2 3 4 5; do \
	  if launchctl bootstrap "$$domain" "$$plist"; then ok=1; break; fi; \
	  sleep 1; \
	done; \
	[ "$$ok" -eq 1 ]

install-cloud: install-config
	mkdir -p ~/bin ~/Library/LaunchAgents ~/Library/Logs
	# Build first: if swiftc fails, make stops before the scripts are replaced.
	swiftc -O -o ~/bin/evict-item.new evict_item.swift
	mv ~/bin/evict-item.new ~/bin/evict-item
	cp cloudspace_report.sh cloudspace_evict.sh ~/bin/
	chmod +x ~/bin/cloudspace_report.sh ~/bin/cloudspace_evict.sh
	sed "s|\$${HOME}|$(HOME)|g" com.craig.cloudspace-report.plist > ~/Library/LaunchAgents/com.craig.cloudspace-report.plist
	domain="gui/$$(id -u)"; \
	plist="$$HOME/Library/LaunchAgents/com.craig.cloudspace-report.plist"; \
	launchctl bootout "$$domain" "$$plist" || true; \
	ok=0; \
	for _ in 1 2 3 4 5; do \
	  if launchctl bootstrap "$$domain" "$$plist"; then ok=1; break; fi; \
	  sleep 1; \
	done; \
	[ "$$ok" -eq 1 ]

# Never overwrites an existing config.
install-config:
	mkdir -p "$(CONFIG_DIR)"
	[ -e "$(CONFIG_DIR)/config" ] || cp config.example "$(CONFIG_DIR)/config"

uninstall:
	launchctl bootout gui/$$(id -u) ~/Library/LaunchAgents/com.craig.diskspace-guard.plist || true
	launchctl bootout gui/$$(id -u) ~/Library/LaunchAgents/com.craig.cloudspace-report.plist || true
	rm -f ~/Library/LaunchAgents/com.craig.diskspace-guard.plist
	rm -f ~/Library/LaunchAgents/com.craig.cloudspace-report.plist
	rm -f ~/bin/diskspace_guard.sh ~/bin/cloudspace_report.sh ~/bin/cloudspace_evict.sh ~/bin/evict-item

# Every test uses a temp HOME and stubs; none touches real files. Runs under
# /bin/bash 3.2, the shell launchd uses.
test:
	@failed=0; for t in tests/*.sh; do echo "== $$t"; /bin/bash "$$t" || failed=1; done; exit $$failed

.PHONY: install install-cloud install-config uninstall test
