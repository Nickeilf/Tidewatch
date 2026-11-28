.PHONY: build app install run test dump snapshot snapshot-zh icon clean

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

snapshot: build ## Re-render the English README screenshots from sample data
	.build/release/AgentTracker --snapshot docs/images

snapshot-zh: build ## Re-render the Chinese README screenshots
	.build/release/AgentTracker --snapshot docs/images/zh --lang zh-Hans

icon: build     ## Re-render docs/images/logo.png and Resources/AppIcon.icns
	.build/release/AgentTracker --logo docs/images/logo.png
	scripts/make-icon.sh docs/images/logo.png Resources/AppIcon.icns

clean:
	rm -rf .build build
