# Movilízate RD

[Español](../README.md) · [Latest release](https://github.com/Joypawbs/metro-santo-domingo/releases/latest) · [Privacy](privacidad.md#privacy-policy-english-summary) · [MIT license](../LICENSE)

Movilízate RD is an independent iPhone trip planner for Santo Domingo, Dominican Republic. Riders can look up stations, compare transfers and estimate fares across the Metro, cable cars and selected SIT and OMSA bus corridors. The route engine works offline. The app is independent of OPRET, FITRAM and the Dominican government.

## Try it

Download the unsigned `.ipa` from the latest release and sign it with AltStore or Sideloadly. The app supports iOS 16 and later.

In **Route**, select **Mamá Tingó** and **Concepción Bona** with the bus option off. The planner switches from Line 1 to Line 2 at Juan Pablo Duarte. Staying inside the paid area counts as one free internal transfer. The [reference test](../tools/referencia/utils/transitEngine.test.ts) checks that the fare stays at RD$20.

The wallet tracks balances entered by the rider. NFC payments are simulated. Travel times are estimates. Cloud assistance is optional.

## Explore the code

- [SwiftUI app](../ios/MetroSD/) and [widgets](../ios/MetroSDWidgets/) use a [Swift route engine](../ios/MetroSD/Domain/TransitEngine.swift). The Xcode scheme is named **MetroSD**.
- A [TypeScript reference implementation](../tools/referencia/) generates test cases for [XCTest](../ios/MetroSDTests/GoldenTests.swift). With Node.js 22, run `npm ci`, `npm test` and `npm run datos` from the repository root to generate the fixtures.
- [Service updates](../ios/MetroSD/Resources/servicio.json) include sources and validity information. Corrections are welcome in English or Spanish. Include the line, station, date and a public source if available.

[Contribution guide in Spanish](../CONTRIBUTING.md) · [Report an issue](https://github.com/Joypawbs/metro-santo-domingo/issues/new/choose)

The source code is MIT-licensed. [OpenStreetMap data](https://www.openstreetmap.org/copyright) © OpenStreetMap contributors is licensed under the ODbL. Third-party names, logos and assets retain their own terms.
