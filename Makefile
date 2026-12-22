.PHONY: init check plan diff deploy deploy-minimal deploy-with-panel deploy-with-bot backup logs clean clean-all help

# Settings
INVENTORY ?= inventory/hosts.ini
PLAYBOOK  := playbooks/deploy.yml
BACKUP_PLAYBOOK := playbooks/backup.yml
VERBOSE   ?=

help:
	@echo "Telemt Stack Ansible — proxy stack management"
	@echo ""
	@echo "Usage:"
	@echo "  make init          # Create local configs from examples"
	@echo "  make check         # Ansible syntax check only"
	@echo "  make plan          # Preview changes (--check --diff, read-only)"
	@echo "  make deploy        # Apply deployment using all.yml settings"
	@echo "  make deploy-minimal    # Telemt only (temporary override)"
	@echo "  make deploy-with-panel # Telemt + Panel (temporary override)"
	@echo "  make deploy-with-bot   # Telemt + Bot (temporary override)"
	@echo "  make backup        # Create a timestamped stack configuration backup"
	@echo "  make logs          # Follow container logs over SSH"
	@echo "  make clean         # Delete generated local secrets"
	@echo "  make clean-all     # Delete secrets.yml and all.yml"

init:
	@cp -n secrets/secrets.yml.example secrets/secrets.yml 2>/dev/null || true
	@chmod 600 secrets/secrets.yml
	@cp -n inventory/hosts.ini.example inventory/hosts.ini 2>/dev/null || true
	@cp -n group_vars/all.yml.example group_vars/all.yml 2>/dev/null || true
	@echo "secrets/secrets.yml created. Edit and run 'make deploy'"

check:
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) --syntax-check
	ansible-playbook $(BACKUP_PLAYBOOK) -i $(INVENTORY) --syntax-check

plan:
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) --check --diff $(VERBOSE)

diff: plan

deploy:
	@echo "Deploy using all.yml settings"
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) $(VERBOSE)

deploy-minimal:
	@echo "Deploy: Telemt only (no panel or bot)"
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) -e '{"deploy_panel": false, "deploy_bot": false}' $(VERBOSE)

deploy-with-panel:
	@echo "Deploy: Telemt + Panel"
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) -e '{"deploy_panel": true, "deploy_bot": false}' $(VERBOSE)

deploy-with-bot:
	@echo "Deploy: Telemt + Bot"
	ansible-playbook $(PLAYBOOK) -i $(INVENTORY) -e '{"deploy_panel": false, "deploy_bot": true}' $(VERBOSE)

backup:
	ansible-playbook $(BACKUP_PLAYBOOK) -i $(INVENTORY) $(VERBOSE)

logs:
	ansible telemt_servers -b -a "docker compose -f {{ telemt_base_dir }}/docker-compose.yml logs -f"

clean:
	@rm -f secrets/secrets.yml secrets/panel-credentials.txt
	@echo "Local secrets have been deleted."

clean-all:
	@rm -f secrets/secrets.yml
	@rm -f group_vars/all.yml
	@echo "secrets.yml and all.yml have been deleted"
