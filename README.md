# Prakash Electronics Android

Flutter storefront for Prakash Electronics. Home, product browsing and details,
service listings, the cart and customer accounts use native Flutter screens.
Checkout, repair booking, order history and Pulse AI use the existing storefront
pages inside Android WebView so they share the website's business logic.

## Configuration

Set `PRAKASH_SITE_ORIGIN` in `.env` if you need a different HTTPS storefront.
Use `.env.example` to restore the default configuration. Only public configuration
belongs in this file, because build-time environment values are included in the
APK. The app does not need a Meta token or MongoDB credentials. The storefront
backend serves the `/api/customer-app` endpoints and uses its existing WhatsApp
OTP configuration.

## Run and build

```sh
flutter pub get
flutter run --dart-define-from-file=.env
flutter test
flutter build apk --release --dart-define-from-file=.env
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`. The
default local build uses Android's development signing configuration. Provision
the project's release signing key separately before Play Store distribution.
