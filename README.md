# Cunning Document Scanner

### In Loving Memory of Marcel Pater 🌟

> *“A new star has lit up in the sky... one that will shine brightly and guide us forever.”*
>
> This repository is dedicated to the memory of its creator and owner, **Marcel Pater**.
> Thank you, Marcel, for your passion, your dedication, and for sharing your light with the world. You will always be remembered.
>
> His work lives on, and this project continues to be maintained in his honor.

---

Cunning Document Scanner is a Flutter-based document scanner application that enables you to capture images of paper documents and convert them into digital files effortlessly. This application is designed to run on Android and iOS devices with minimum API levels of 24 and 13, respectively.

## Key Features

- Fast and easy document scanning.
- Conversion of document images into digital files, including direct PDF export.
- Support for both Android and iOS platforms.
- Minimum requirements: API 24 on Android, iOS 13 on iOS.
- Limit the number of scanned pages on both platforms.
- Import images from the gallery on both platforms, with manual cropping.
- No third-party runtime dependencies.

A state of the art document scanner with automatic cropping function.

> [!NOTE]
> Automatic edge detection is provided by ML Kit on Android and by Vision on iOS. On Android devices without Google Play Services the plugin falls back to a built-in scanner where the crop area starts as a fixed rectangle and is positioned by the user.

<img src="https://user-images.githubusercontent.com/1488063/167291601-c64db2d5-78ab-4781-bc7a-afe7eb93e083.png" height ="400"  alt=""/>
<img src="https://user-images.githubusercontent.com/1488063/167291821-3b66d0bb-b636-4911-a572-d2368dc95012.jpeg" height ="400"  alt=""/>
<img src="https://user-images.githubusercontent.com/1488063/167291827-fa0ae804-1b81-4ef4-8607-3b212c3ab1c0.jpeg" height ="400"  alt=""/>

## Project Setup
Follow the steps below to set up your Flutter project on Android and iOS.

### **Android**

#### Minimum Version Configuration
Ensure you meet the minimum version requirements to run the application on Android devices.
In `android/app/build.gradle`, verify that `minSdkVersion` (or `minSdk`) is at least **24**:

```gradle
android {
    ...
    defaultConfig {
        ...
        minSdkVersion 24
        ...
    }
}
```

#### Permission Configuration
Ensure camera permission is declared in your app's `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.CAMERA"/>
```

#### Localization
The scanner on Android combines screens that choose their language in two different ways:

- **Google's ML Kit scanner** (the camera, gallery import, review and filter screens of the `camera` and `cameraAndGallery` sources) and the **system photo picker** (`ScannerSource.gallery`) run outside your app and always follow the **system** language.
- **The plugin's cropper** (shown after picking images with `ScannerSource.gallery`, and whenever ML Kit is unavailable) uses the plugin's built-in translations (31 languages) and follows **your app's** language, as Flutter does.

By default your app follows the system language, so every screen matches and nothing needs to be configured.

**Per-app language (Android 13+).** When your app declares a [`localeConfig`](https://developer.android.com/guide/topics/resources/app-languages) and the user chooses a language for it in the system settings, Flutter and the plugin's cropper switch to that language, but ML Kit and the photo picker stay in the system language. ML Kit offers no way to set its language, so this mix cannot be avoided from the plugin. An in-app language picker that only changes the `locale` of your `MaterialApp` changes Flutter's text alone.

> [!NOTE]
> If your app limits the languages it packages with `localeFilters` (formerly `resourceConfigurations`), the plugin's translations for every other language are removed from the build too, and the cropper falls back to English for them. The same fallback applies to a language the plugin does not ship, which you can translate yourself as described in [Android: text, colors and dimensions](#android-text-colors-and-dimensions).

### **iOS**

#### Minimum Version Configuration
Ensure you meet the minimum version requirements to run the application on iOS devices:
* Set the **iOS Deployment Target** in Xcode (under Minimum Deployments) to at least **13.0**.
* If your project still uses CocoaPods, make sure the platform version is at least **13.0** in your `ios/Podfile`:

  ```ruby
  platform :ios, '13.0'
  ```

#### Permission Configuration
Add the [NSCameraUsageDescription](https://developer.apple.com/documentation/bundleresources/information_property_list/nscamerausagedescription) key to your app's `ios/Runner/Info.plist` file with a description of why your app needs camera access:

```xml
<key>NSCameraUsageDescription</key>
<string>Access to the camera is required to scan documents.</string>
```

> [!IMPORTANT]
> This key is mandatory. iOS terminates any app that requests camera access without it.

> [!NOTE]
> The plugin requests the camera permission itself, through `AVCaptureDevice`, and carries **no permission dependency** — there is nothing to add to your `pubspec.yaml` and no preprocessor macro to configure in your `Podfile`. The permission is only requested when the flow actually opens the camera: `ScannerSource.gallery` uses the system photo picker and prompts for nothing.

#### Localization Configuration
The scanner on iOS combines Apple's document camera (`VNDocumentCameraViewController`: the camera, preview, crop, filter and edit screens) with the plugin's own screens (the Camera/Gallery source sheet and the gallery cropper, translated into 31 languages, including Catalan, Basque and Galician). Both are shown in the language **your app** resolves to, not the device language, so a single setting in your `Info.plist` controls every screen. If your app only declares English, the whole scanner stays in English on a device set to any other language.

Declare the languages your app supports in `ios/Runner/Info.plist`:

```xml
<key>CFBundleLocalizations</key>
<array>
  <string>en</string>
  <string>es</string>
  <!-- every language your app supports -->
</array>
```

An app available in a single language declares only that one. An app only in Spanish that declares just `es` shows the whole scanner in Spanish, whatever the device language.

The plugin ships 31 languages. If your app declares a language outside that list, Apple's screens can still be translated while the plugin's fall back to English, so provide the plugin's strings for that language yourself as described in [iOS: text](#ios-text).

Alternatively, enabling mixed localizations makes the whole scanner follow the device language instead, including languages your app does not declare:

```xml
<key>CFBundleAllowMixedLocalizations</key>
<true/>
```

> [!NOTE]
> iOS caches the language it resolves for an app. After changing either key, uninstall the app from the device before running it again, or the change may not show.

##### Multilingual apps
Once `CFBundleLocalizations` lists more than one language, iOS adds a **Language** option to your app's page in the Settings app. Choosing a language there restarts your app in it, and Flutter, Apple's scanner screens and the plugin all switch together, provided your `MaterialApp` declares the same languages in `supportedLocales` and does not set `locale`. The [example app](example/lib/main.dart) is set up this way.

An in-app language picker that only changes the `locale` of your `MaterialApp` changes Flutter's text alone: iOS offers no way to switch the language of Apple's scanner screens at runtime, so they keep the language iOS resolved for the app. To let users change the language from inside your app, send them to its Settings page instead, for example with [`app_settings`](https://pub.dev/packages/app_settings) or by opening `UIApplication.openSettingsURLString`.

## How to use ?

The easiest way to scan is:

```dart
   final result = await CunningDocumentScanner.scanDocuments();
   if (result != null) {
      print(result.images); // one file path per page
   }
```

`scanDocuments()` returns a `ScanResult`, or `null` when the user cancels, on every platform. A `ScanResult` holds:

* **`images`**: the page image paths, in page order. Empty if you asked for a PDF only.
* **`pdf`**: the PDF path, or `null` if you did not ask for a PDF.
* **`discardedPages`**: how many pages went over `noOfPages` and were dropped. See [Page Limit](#page-limit).

> [!NOTE]
> `getPictures()` is deprecated in favour of `scanDocuments()` and will be removed in 4.0.0. It still works and returns the same `List<String>` as before. To migrate, read `result.images`, or `result.pdf` where you passed `asPdf: true`.

### File Lifetime

The returned paths point to files the plugin owns, and the two platforms treat them differently.

On iOS they live in `Library/Caches/cunning_document_scanner/`, a real cache directory: it is excluded from backups and the system may reclaim it at any time.

On Android they live in your application's private external pictures directory. Other applications cannot read it, but it is **not** a cache. Android will not clear it for you, so the files stay until something removes them. The plugin excludes that directory from Auto Backup on your behalf, so scans are not uploaded to the user's Google Drive backup.

If your own application already declares `android:dataExtractionRules` or `android:fullBackupContent` in its manifest, the Android manifest merger will fail the build with an `Attribute ... also present at [:cunning_document_scanner]` error, because both the plugin and your application are setting the same manifest attribute. Add `tools:replace="android:dataExtractionRules,android:fullBackupContent"` to the `<application>` tag in your own `AndroidManifest.xml` to keep your rules and resolve the conflict — your declaration wins, so you decide whether to keep excluding the scans directory yourself.

Copy anything you need to keep to your own storage.

Call `cleanCache()` to remove the rest. It only deletes files this plugin wrote — your application's own images and PDFs are never touched:

```dart
   await CunningDocumentScanner.cleanCache();
```

### Error Handling

The plugin throws standard Dart exceptions when invalid parameters are supplied or permissions are denied:

* **`ArgumentError`**: Thrown if `noOfPages` is less than or equal to `0`, or if `jpgCompressionQuality` is outside `0.0` - `1.0`.
* **`CunningDocumentScannerException`**: Thrown if camera permission is denied by the user, or if a native scanning error occurs. The native error code is available as `e.code` (for example `ALREADY_ACTIVE`, `NO_ACTIVITY`, `UNAVAILABLE`).

```dart
try {
  final result = await CunningDocumentScanner.scanDocuments(noOfPages: 5);
} on ArgumentError catch (e) {
  print("Invalid argument: $e");
} on CunningDocumentScannerException catch (e) {
  print("Scanner error [${e.code}]: ${e.message}");
}
```

### PDF Export (Cross-Platform)

Use `output` to choose the files a scan produces: page images (the default), a single PDF, or both at once:

```dart
   final result = await CunningDocumentScanner.scanDocuments(
      output: ScanOutput.imagesAndPdf,
   );
   print(result?.pdf);    // '/path/to/DOCUMENT_SCAN_....pdf'
   print(result?.images); // ['/path/to/DOCUMENT_SCAN_...-0.jpg', ...]
```

With `ScanOutput.pdf` only the PDF is kept, and `images` is empty.

### Scanner Source (Cross-Platform)

Configure where images are acquired from using the `scannerSource` parameter:

* **Camera only (Default)**: Opens the camera directly.
* **Gallery only**: Opens the system photo gallery directly.
* **Camera and Gallery**: Opens a selection menu (iOS) or shows a gallery shortcut (Android) letting the user choose.

```dart
   final result = await CunningDocumentScanner.scanDocuments(
      scannerSource: ScannerSource.cameraAndGallery,
   );
```

### Page Limit

`noOfPages` caps how many pages a scan returns. Android's scanner and the iOS photo picker enforce it while the user scans, so the limit cannot be exceeded. The iOS document camera and the Android gallery picker cannot enforce it, so pages past the limit are dropped after the fact. `ScanResult.discardedPages` tells you how many, so you can let the user know:

```dart
   final result = await CunningDocumentScanner.scanDocuments(noOfPages: 5);
   if (result != null && result.discardedPages > 0) {
      print('Only the first 5 pages were kept');
   }
```

### Testing Your App

Every call goes through `CunningDocumentScannerPlatform.instance`, which you can replace with a fake in your own tests so they run without a device:

```dart
class FakeScanner implements CunningDocumentScannerPlatform {
  @override
  Future<ScanResult?> scanDocuments({
    required int noOfPages,
    required ScannerSource scannerSource,
    required ScanOutput output,
    required AndroidScannerMode androidScannerMode,
    IosScannerOptions? iosScannerOptions,
  }) async => const ScanResult(images: ['/tmp/page-0.jpg']);

  @override
  Future<void> cleanCache() async {}
}

void main() {
  setUp(() => CunningDocumentScannerPlatform.instance = FakeScanner());
  // ...
}
```

### Android Specific

There are some features in Android that allow you to adjust the scanner that will be ignored in iOS:

```dart
   final result = await CunningDocumentScanner.scanDocuments(
      noOfPages: 1, // Limit the number of pages to 1
      androidScannerMode: AndroidScannerMode.base, // Use ML Kit base mode on Android (Optional)
   );
```



### iOS Specific

On iOS it is possible to configure which image format should be used to save of the document scans. Available options are PNG (default) or JPEG. In certain situations the JPEG format could drastically reduce the file size of the final scan. If you choose to use JPEG you can also specify a compression quality, where 0.0 is highest compression (lowest quality) and 1.0 (default) is the lowest compression (highest quality). Example usage is:

```dart
   // Returns images in JPEG format with a compression quality of 50%. 
   final result = await CunningDocumentScanner.scanDocuments(
      iosScannerOptions: IosScannerOptions(
         imageFormat: IosImageFormat.jpg,
         jpgCompressionQuality: 0.5,
      ),
   );
```

#### Cropper Filters

Images imported from the gallery go through the plugin's own cropper, which offers **Original**, **Color**, **Grayscale** and **B&W** filters. You can preselect one, and hide the selector entirely if you want a crop-only flow:

```dart
   final result = await CunningDocumentScanner.scanDocuments(
      scannerSource: ScannerSource.gallery,
      iosScannerOptions: IosScannerOptions(
         defaultFilter: IosDocumentFilter.blackAndWhite,
         showFilterBar: false, // every page keeps defaultFilter
      ),
   );
```

> [!NOTE]
> These options only affect the plugin's cropper. The system document camera (`VNDocumentCameraViewController`) applies its own processing and VisionKit exposes no scanner mode or filter toggle for it.

#### Single-Page Camera

The system document camera has no page limit: after the first page it keeps scanning and only finishes when the user taps **Save**, so `noOfPages: 1` can only drop the extra pages afterwards. For flows that always take exactly one page (a receipt, an ID, an invoice), set `singlePageCamera` and the plugin shows its own camera instead:

```dart
   final result = await CunningDocumentScanner.scanDocuments(
      noOfPages: 1,
      iosScannerOptions: IosScannerOptions(singlePageCamera: true),
   );
```

- The document is outlined live (Vision document segmentation).
- In **Auto** mode it is captured once it has been held steady for about a second; in **Manual** mode the shutter captures it. Flash can be set to Auto, On or Off.
- The capture then opens the plugin's cropper with the detected corners, so the user can adjust them, rotate or pick a filter (`defaultFilter` and `showFilterBar` apply). **Done** ends the scan; cancelling returns to the camera for a retake.

The option is ignored when `noOfPages` is greater than 1, which keeps using the system document camera.

## Customization

The plugin's native UI reads its text and colors from named resources, and it looks in **your** application before its own. Redeclaring a name in your app therefore overrides it — no fork and no configuration.

### Android: text, colors and dimensions

Declare any of the plugin's resources in your own `android/app/src/main/res/`. Android merges a library's resources into the application's, and **the application wins**, so your value is the one that ships.

```xml
<!-- android/app/src/main/res/values/colors.xml -->
<resources>
    <color name="cunning_black">#101820</color>                          <!-- cropper background -->
    <color name="cunning_done_button_inner_circle_color">#FFD166</color> <!-- confirm button -->
    <color name="cunning_page_progress_label_text">#FFFFFF</color>
    <color name="cunning_page_progress_label_background">#99000000</color>
</resources>
```

```xml
<!-- android/app/src/main/res/values-es/strings.xml -->
<resources>
    <string name="cunning_crop_page_progress">Ajusta el documento (%1$d/%2$d)</string>
</resources>
```

The same works for every `cunning_`-prefixed dimension, so button sizes and paddings can be adjusted too. Keep the positional specifiers (`%1$d`, `%2$d`) in any string that has them.

### iOS: text

Declare the plugin's key in your app's `Localizable.strings`. The plugin resolves each key against the main bundle first and falls back to its own translations only when your app does not define it:

```
/* ios/Runner/es.lproj/Localizable.strings */
"cunning_document_scanner_crop_title" = "Ajusta el documento (%1$d/%2$d)";
"cunning_document_scanner_camera" = "Hacer foto";
"cunning_document_scanner_gallery" = "Elegir de la galería";
```

The available keys are `camera`, `gallery`, `cancel`, `crop_title`, `discard_title`, `discard_message`, `discard`, `filter_original`, `filter_color`, `filter_grayscale` and `filter_bw`, plus the [single-page camera](#single-page-camera) texts `camera_searching`, `camera_move_closer`, `camera_hold_steady`, `camera_capturing`, `camera_processing`, `camera_auto`, `camera_manual`, `camera_capture`, `camera_flash_auto`, `camera_flash_on` and `camera_flash_off`, each prefixed with `cunning_document_scanner_`. See [`en.lproj/Localizable.strings`](ios/cunning_document_scanner/Sources/cunning_document_scanner/Resources/en.lproj/Localizable.strings) for the full list.

> [!NOTE]
> Colors on iOS are currently hard-coded in Swift and cannot be overridden this way. Only text is customizable on that platform.

## Installation

Add `cunning_document_scanner` as a dependency in your `pubspec.yaml` file:

```yaml
dependencies:
  cunning_document_scanner: ^3.0.0
```

Or run:

```bash
flutter pub add cunning_document_scanner
```

---

## Local Development / Example Setup

If you want to contribute to this plugin or run the example app locally:

1. Clone this repository:

   ```bash
   git clone https://github.com/vicajilau/cunning_document_scanner.git
   ```

2. Navigate to the example directory:

   ```bash
   cd cunning_document_scanner/example
   ```

3. Install dependencies:

   ```bash
   flutter pub get
   ```

4. Run the application:

   ```bash
   flutter run
   ```

## Naming Conventions

These rules exist because a Flutter plugin's native resources do not live in a namespace of their own — they are merged into whatever application installs the plugin.

### Android resources

**Every resource must start with `cunning_`.** This covers strings, colors, dimens, integers, styles, view IDs, and the file names of layouts, drawables, animators and XML resources.

```xml
<!-- Correct -->
<string name="cunning_crop_page_progress">Crop Page %1$d of %2$d</string>
<color name="cunning_black">#000000</color>

<!-- Wrong: collides with the host application -->
<string name="crop_page_progress">Crop Page %1$d of %2$d</string>
<color name="black">#000000</color>
```

The reason is that Android merges a library's resources into the application's resource table, and **on a name collision the application's value wins**. An app declaring something as ordinary as `<color name="black">` would silently restyle this plugin's scanner. The rule is enforced by `resourcePrefix = "cunning_"` in [`android/build.gradle.kts`](android/build.gradle.kts), so AGP flags any resource that forgets it.

The prefix is what turns that hazard into the deliberate extension point described under [Customization](#customization): names are unlikely to be hit by accident, but an application that redeclares one on purpose gets exactly the override it asked for. Treat every `cunning_`-prefixed resource name as public API and rename it only in a major release.

Framework attributes inside a style (`<item name="android:windowFullscreen">`) are attribute references, not resources, and are left alone.

### iOS localization keys

Keys in `Localizable.strings` are prefixed `cunning_document_scanner_`, for the same reason: the plugin looks the key up in the host application's main bundle first, so that an app can override any string it wants, and only falls back to its own bundle.

```
"cunning_document_scanner_crop_title" = "Crop Page %1$d of %2$d";
```

### Adding or changing a user-visible string

Both platforms ship the same 31 languages and are expected to stay in step:

1. Add the key to `ios/.../Resources/en.lproj/Localizable.strings` and to **all** the other `*.lproj` files.
2. Add the matching `cunning_`-prefixed string to `android/src/main/res/values/strings.xml` and to **all** the `values-*/strings.xml` files.
3. Use positional format specifiers (`%1$d`, `%2$d`) so both platforms can share the same wording, and so translators can reorder them.

On both platforms the plugin's strings follow the language the host application resolves to, as described in the [Android](#localization) and [iOS](#localization-configuration) localization sections above.

Hebrew and Indonesian use the legacy Android qualifiers `values-iw` and `values-in`, and Chinese uses BCP47 script tags (`values-b+zh+Hans`, `values-b+zh+Hant`) so the variant is chosen by script rather than by country.

## Contributions

Contributions are welcome. If you want to contribute to the development of Cunning Document Scanner, follow these steps:

1. Fork the repository.
2. Create a branch for your contribution: `git checkout -b your_feature`
3. Make your changes and commit: `git commit -m 'Add a new feature'`
4. Push the branch: `git push origin your_feature`
5. Open a pull request on GitHub.

## Issues and Support

If you encounter any issues or have questions, please open an [issue](https://github.com/vicajilau/cunning_document_scanner/issues). We're here to help.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for more details.