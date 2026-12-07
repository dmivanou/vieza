# Vieža

An offline iPhone guide to landmarks in Belarus. The first towns are Mir and Nesvizh: you rotate a 3D miniature of the town, pick a building, read its history and find parking, food, shops and toilets nearby. The map and place cards work without a network connection, and there is a tabletop AR mode.

Status: in development, pilot scope is Mir and Nesvizh.

## Screenshots

<p>
  <img src="screenshots/mir-day.jpg" width="240" alt="Mir miniature with nearby places">
  <img src="screenshots/mir-castle-night.jpg" width="240" alt="Mir Castle at night">
  <img src="screenshots/nesvizh-card.jpg" width="240" alt="Nesvizh Castle place card">
</p>

Map data © OpenStreetMap contributors.

## Stack

- Swift, SwiftUI, RealityKit, ARKit, MapKit, iOS 18+
- Scenes prepared in Blender and exported to USDZ, with Python tooling for resource preparation and checks
- XCTest unit tests and XCUITest UI tests

## Structure

| Folder | What is inside |
|---|---|
| `App/Domain` | Place, category, fact and revision types; pure selection and routing logic |
| `App/Content` | Reads and validates the offline content package (JSON) |
| `App/Features` | Explore screen, filters, place list, cards and history |
| `App/Scene` | Loads the 3D scene, camera control, projection of labels to screen |
| `Tests`, `UITests` | Unit tests for catalogue, framing and walks; UI tests for key flows |
| `tools` | Python and Swift scripts that prepare scene resources and verify routes and markers |
| `architecture` | Architecture notes, content package contract and JSON schema (in Russian) |

## Testing approach

The app is built around a critical path: open it in airplane mode, rotate the miniature, pick a place and read its card. Requirements describe verifiable scenarios, and an acceptance matrix covers them on a real iPhone. Unit tests check the content catalogue, scene framing and walking routes; UI tests check navigation between the overview, panels and cards.

## Building

3D models, textures, audio and photos are not published in this repository (size and source rights), so the project will not run as is. The code, tests and package contract show how the app is put together.

---

Author: Dzmitry Ivanou, QA engineer. Development was done with AI coding agents under my design, review and testing.
