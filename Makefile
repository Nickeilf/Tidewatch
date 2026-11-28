.PHONY: build app install run test dump snapshot clean

build:          ## Compile a release binary
	swift build -c release

app:            ## Build build/AgentTracker.app
	scripts/build-app.sh

install:        ## Build and copy the app to ~/Applications
	scripts/build-app.sh --install

run: app        ## Build and launch the app
	-pkill -f AgentTracker.app/Contents/MacOS/AgentTracker
	open build/AgentTracker.app

test:           ## Run unit tests
	swift test

dump: build     ## Print what AgentTracker reads on this Mac, without the UI
	.build/release/AgentTracker --dump

snapshot: build ## Re-render the README screenshots from sample data
	.build/release/AgentTracker --snapshot docs/images

clean:
	rm -rf .build build
