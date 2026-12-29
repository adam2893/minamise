# App Store screenshots

Real app screens with a short caption, using original generated artwork.

1. `python3 make_demo_media.py /tmp/demo` makes the demo photos and videos (needs numpy, Pillow and ffmpeg).
2. On a throwaway simulator, add the files to Photos (`xcrun simctl addmedia`) and set the clock to 9:41
   (`xcrun simctl status_bar <id> override --time 9:41`).
3. Run `MinamiseUITests/StoreScreenshotTests` with these variables set for `xcodebuild`:
   `TEST_RUNNER_DEMO_MEDIA=/tmp/demo TEST_RUNNER_SHOT_DIR=/tmp/shots/phone`.
   The video test takes several minutes in the simulator.
4. `python3 add_captions.py /tmp/shots/phone ../screenshots/en-US` writes the captioned images.

Use a 6.9-inch iPhone (1320 x 2868) and a 13-inch iPad (2064 x 2752).
Check every image by eye before uploading.
