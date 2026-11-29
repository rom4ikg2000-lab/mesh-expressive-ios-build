name: Check iOS build environment
on: [push, workflow_dispatch]
jobs:
  check:
    runs-on: macos-15
    steps:
      - name: Check Xcode
        run: |
          xcodebuild -version
          xcrun --sdk iphoneos --show-sdk-version
