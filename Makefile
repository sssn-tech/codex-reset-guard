.PHONY: help app cli test check previews walkthrough cli-demo package

help:
	@echo "make app       Build the desktop app in build/ without launching it"
	@echo "make cli       Build the standalone service and CLI in build/cli/"
	@echo "make test      Run the Swift suite and the isolated CLI integration test"
	@echo "make check     Check the repository, run tests and build both targets"
	@echo "make previews  Render screenshots with a simulated account"
	@echo "make walkthrough  Render the panel GIFs with FFmpeg"
	@echo "make cli-demo  Render the CLI GIFs with FFmpeg"
	@echo "make package   Package the current Git commit in build/release/"

app:
	GUARD_BUILD_DIR="$(CURDIR)/build" /bin/bash plugin/launch.sh --build-only

cli:
	/bin/bash plugin/build-cli.sh

test:
	/bin/bash tests/run.sh
	/bin/bash tests/headless.sh

check:
	/usr/bin/python3 scripts/check.py
	$(MAKE) test
	$(MAKE) app cli

previews:
	/bin/bash scripts/previews.sh

walkthrough:
	/bin/bash scripts/walkthrough.sh

cli-demo:
	/bin/bash scripts/walkthrough.sh cli

package:
	/bin/bash scripts/package.sh
