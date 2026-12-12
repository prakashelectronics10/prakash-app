# Prakash Electronics Android

Flutter storefront for Prakash Electronics. The catalog, WhatsApp sign-in,
checkout, order history, repair booking, customer support and Pulse AI use
dedicated in-app screens. Razorpay payments use the Android SDK.

## Configuration

`PRAKASH_SITE_ORIGIN` in `.env` points to the HTTPS storefront. The website
backend owns Meta and Razorpay credentials. Checkout receives a public Razorpay
key and a server-created payment order. Payment confirmation uses the validated
provider signature or the server's reconciliation result.

## Android builds

```sh
flutter pub get
flutter test
flutter build apk --release --dart-define-from-file=.env
PRAKASH_UNSIGNED_BUNDLE=1 flutter build appbundle --release --dart-define-from-file=.env
```

GitHub Actions packages the APK and AAB together. Without signing secrets the
APK uses development signing and the AAB is unsigned. To build for Play Console,
set the GitHub Actions secrets `PRAKASH_UPLOAD_KEYSTORE_BASE64`,
`PRAKASH_UPLOAD_STORE_PASSWORD`, `PRAKASH_UPLOAD_KEY_ALIAS` and
`PRAKASH_UPLOAD_KEY_PASSWORD` using the project's Play upload key. The workflow
uses the keystore temporarily on the runner and signs both outputs.
