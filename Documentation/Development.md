# Development

Run `bash Scripts/setup.sh` after cloning. It checks the Mac, builds the app and opens it in the simulator with demo data.

To work in Xcode, open the BonchHub scheme with Xcode 26.6 or newer and select an iPhone simulator. Install the watchOS platform even for iPhone builds because the Watch app and extension are embedded. The project includes the C++ rendering package under Packages/RLottie.

Run `bash Scripts/check.sh` from a Git checkout to check tracked files, documentation links, the search catalogue and both campus directories. It does not need Xcode. Run `bash Tests/build.sh` on an Apple Silicon Mac with Xcode selected for a clean unsigned simulator build. It checks the resulting service URL and embedded extensions.

To build the demo, open a screen and save a screenshot, run `bash Scripts/demo.sh menu/navigator`. [Features.md](Features.md) lists the routes. In Xcode, add `BONCH_PREVIEW_ROUTE` to the Run environment. Try `menu/navigator`, `messages/users` or `profile`. Remove it for normal startup. Let the map finish loading before capturing a screenshot.

For a smoke test, open a day in ДЕМО-01, select another floor in the navigator, open a sample conversation and check the profile. A paired Watch simulator or real devices are needed to verify schedule transfer.
