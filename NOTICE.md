# Credits and licenses

Flox Island is released under the GPL-3.0 license. The full license text is in the LICENSE file.

- `NotchShape.swift` and `DynamicIslandShape.swift` come from the GPL-3.0 licensed DynamicNotch project by Jackson Storm and the DynamicNotch contributors. Source revision: [731df69](https://github.com/jackson-storm/DynamicNotch/commit/731df69).
- [Atoll](https://github.com/Ebullioscopic/Atoll) and [The Boring Notch](https://github.com/TheBoredTeam/boring.notch) were studied for the music and lyrics flows.
- [Yams](https://github.com/jpsim/Yams) reads LRCLIB's word-timed Lyricsfile YAML format. Its MIT license is included in the app bundle.
- [BetterDisplay](https://betterdisplay.pro/) was used as a reference for the display menu features.
- The helper framework and Perl wrapper in `Vendor/MediaRemoteAdapter` are the BSD-3-Clause licensed MediaRemoteAdapter component by Jonas van den Berg and contributors, taken from the same DynamicNotch revision. Its license is included in the app bundle.
- For Apple Silicon DDC/CI support, the bundle contains a helper built from the source of waydabber's MIT licensed [m1ddc](https://github.com/waydabber/m1ddc). Source revision: `9d75fb6c407ac60dc77a9e32c43d60fd0e6d1612`. Flox Island zero-initializes the records so that listing keeps working when IOKit display properties are missing.
- Austin Arlint's MIT licensed [vedid](https://github.com/aarlint/vedid) project was used as a reference for the IOAVService calls and display connection matching in temporary EDID support.
- [EZDisplay](https://github.com/davidnoyes/EZDisplay) was consulted for the HDR CoreDisplay interface, and [overnits](https://github.com/kanapitsas/overnits) for the EDR window.
