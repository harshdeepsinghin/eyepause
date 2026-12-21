# Third-Party Notices

EyePause has **no third-party source-code dependencies**. It is built with Apple's system
frameworks (Foundation, AppKit, SwiftUI, Combine, AVFoundation, CoreAudio, CoreMediaIO,
CoreGraphics, and ServiceManagement).

## Apple system alert sounds

The 14 macOS alert tones (Tink, Glass, Ping, Pop, Purr, Hero, Submarine, Bottle, Blow, Funk, Basso,
Sosumi, Frog, Morse) are **not** bundled in this repository. EyePause loads them at runtime from
`/System/Library/Sounds` on the user's Mac when selected. Those sounds remain the property of
Apple Inc. and are subject to Apple's software license terms.

## Original EyePause tones

The 16 tones in `Support/Sounds/*.wav` are generated deterministically by
`scripts/make-sounds.swift`, which is part of this project. They are original synthesized audio
and are licensed under the project's [MIT License](LICENSE).

## Apple trademarks

EyePause is an independent project and is not affiliated with, sponsored by, or endorsed by Apple
Inc. macOS, Mac, and Apple are trademarks of Apple Inc. Other product names and symbols are used
only for identification purposes.
