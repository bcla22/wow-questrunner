# Developer entry points. Run from the repository root: `make help`.
# WOW_DIR is the game's _forever_ folder; it contains spaces, so it is always quoted below.

PYTHON  ?= $(if $(wildcard .venv/bin/python),.venv/bin/python,python3)
WOW_DIR ?= /mnt/c/Program Files (x86)/World of Warcraft/_forever_
OUT     ?=
LUACHECK ?= luacheck
MDBOOK ?= $(if $(wildcard build/mdbook/mdbook),$(CURDIR)/build/mdbook/mdbook,mdbook)
export WOW_DIR

ADDONS_DIR = $(WOW_DIR)/Interface/AddOns
DEPLOY     = QuestRunner
PKG_ARGS   = $(if $(OUT),--out "$(OUT)")

.DEFAULT_GOAL := help
.PHONY: help deploy test coverage lint check hooks docs book book-serve locales translations translations-upload api changelog flights textures package package-minor package-major package-dry clean

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' Makefile | awk -F':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'
	@echo ""
	@echo "  Variables: WOW_DIR=\"$(WOW_DIR)\""
	@echo "             PYTHON=$(PYTHON)  OUT=<zip folder>"

deploy: ## Copy the addon folder into the game's AddOns folder (then /reload in game)
	@test -d "$(ADDONS_DIR)" || { echo "AddOns folder not found: $(ADDONS_DIR) (set WOW_DIR)"; exit 1; }
	@for d in $(DEPLOY); do \
		if [ -e "$(ADDONS_DIR)/$$d/.git" ]; then \
			echo "refusing: $(ADDONS_DIR)/$$d is a git checkout, not a deploy target"; exit 1; fi; \
		rsync -rt --delete --exclude '.*' "$$d/" "$(ADDONS_DIR)/$$d/" || exit 1; \
		echo "deployed $$d -> $(ADDONS_DIR)/$$d"; \
	done

test: ## Syntax check, solver and Util tests, end-to-end addon run in a mock client (needs lupa)
	$(PYTHON) tools/run_tests.py

coverage: ## Line coverage of the addon by the Lua tests, into build/coverage/ (needs lupa; slow)
	$(PYTHON) tools/coverage.py

lint: ## Run luacheck over the addon and tests (config in .luacheckrc; needs luacheck)
	@command -v "$(LUACHECK)" >/dev/null || { echo "luacheck not found (luarocks install luacheck, or set LUACHECK=path)"; exit 1; }
	"$(LUACHECK)" .

check: ## Run exactly what CI runs: luacheck, the client API check, then make test
	tools/check.sh

hooks: ## Turn on the git pre-commit hook, which runs make check on what is staged
	git config core.hooksPath .githooks

docs: ## Regenerate the settings reference in docs/ and check every docs link (needs lupa)
	$(PYTHON) tools/build_docs.py

book: ## Build the documentation site into build/book/ and check its links (needs mdBook: tools/get_mdbook.sh)
	@command -v "$(MDBOOK)" >/dev/null || { echo "mdbook not found (run tools/get_mdbook.sh, or set MDBOOK=path)"; exit 1; }
	"$(MDBOOK)" build
	$(PYTHON) tools/book.py check

book-serve: ## Preview the documentation site at http://localhost:3000, rebuilding on changes
	"$(MDBOOK)" serve --open

locales: ## Regenerate Locales/enUS.lua (every text to translate) and check the translations (needs lupa)
	$(PYTHON) tools/build_locales.py

translations: ## Download the translations made on CurseForge into Locales/ (needs CURSEFORGE_API_TOKEN, CURSEFORGE_PROJECT_ID)
	$(PYTHON) tools/translations.py fetch

translations-upload: ## Send every English text to CurseForge's translation tool (same variables)
	$(PYTHON) tools/translations.py upload

api: ## Write tests/forever_api.txt from an in-game /qr apidump capture in the game's WTF folder (needs lupa)
	$(PYTHON) tools/build_api.py

changelog: ## Preview the release notes for the commits since the last release
	$(PYTHON) tools/changelog.py

flights: ## Refresh Data/Flights.lua and Data/Transports.lua from OpenMap
	$(PYTHON) tools/build_data.py

textures: ## Redraw the PNGs in QuestRunner/Media/
	$(PYTHON) tools/make_textures.py

package: ## Patch-bump the version, run the checks, zip and verify a release into dist/
	$(PYTHON) tools/package.py $(PKG_ARGS)

package-minor: ## Same, bumping the minor version
	$(PYTHON) tools/package.py --minor $(PKG_ARGS)

package-major: ## Same, bumping the major version
	$(PYTHON) tools/package.py --major $(PKG_ARGS)

package-dry: ## Show what a release would contain, change nothing
	$(PYTHON) tools/package.py --dry-run $(PKG_ARGS)

clean: ## Remove Python caches and release zips
	find . -name __pycache__ -type d -prune -exec rm -rf {} +
	rm -rf dist
