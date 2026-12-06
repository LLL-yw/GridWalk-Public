# GridWalk

GridWalk is a native HarmonyOS motorsport calendar. It brings Formula 1 schedules, session times, and standings into one app, alongside other series such as Formula 2 and Formula 3. Home-screen cards show what is coming up without opening the app, and the calendar displays session times in the selected time zone.

The app uses ArkTS, ArkUI, and HarmonyOS Form Kit. Cached data remains available when a source is temporarily unreachable; missing session times are shown as unconfirmed rather than guessed.

## About this snapshot

This is a pre-release portfolio snapshot based on version 1.0.0, build 71. It is not the current AppGallery build. Uncleared photos, logos, car art, and select course graphics are replaced with neutral assets; historical screenshots and artwork masters are omitted. Existing resource names and application code are preserved. Original-media hash checks do not apply to the replacements. Licensed circuit data, eligible layouts, and attribution notices are retained. [Chinese development notes](README.zh-CN.md) describe the original project.

## Build and test

Open the project in DevEco Studio with the HarmonyOS SDK 26.0.0 (minimum device version: HarmonyOS 6.1 / API 23). Build the entry HAP and use an emulator or a device configured with your own signing credentials. Core checks use Node.js 24: `node --test tests/*.test.cjs`. These checks do not replace an ArkTS build and on-device widget testing. On Node.js 24.22.3, the original commit passed 702 of 719 checks; 17 failed with a TypeScript parser error. This public snapshot passed 696 of 719: the same 17 baseline failures and six original-art checks that no longer match the neutral replacements. No native build has been verified for this public snapshot.

GridWalk is an independent fan project and is not affiliated with any racing series or team.

## Asset notices

The retained community circuit geometry is MIT-licensed; see [the upstream notice](tools/circuits/source/LICENSE.md). The bundled event-track index records source, attribution, and applicable Creative Commons terms for retained course art. Retained adaptations marked CC BY-SA stay under the stated ShareAlike license; entries note the project’s rendering changes. Titillium Web, IBM Plex Mono, and Glow Sans notices are in `entry/src/main/resources/rawfile/fonts/`. The replacement files at the original Formula 1 and Northwell font paths contain unmodified Titillium Web, under its existing SIL OFL notice.
