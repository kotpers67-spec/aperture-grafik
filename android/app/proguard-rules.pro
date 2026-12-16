# Flutter & embedding
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Aperture Grafik native classes, widgets, receivers & canvas renderer
-keep class app.aperturegrafik.mobile.** { *; }

# sqflite
-keep class com.tekartik.sqflite.** { *; }

# flutter_local_notifications & Gson/scheduled receivers
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*

# open_filex
-keep class com.crazecoder.openfile.** { *; }

# local_auth
-keep class androidx.biometric.** { *; }
-keep class io.flutter.plugins.localauth.** { *; }

# flutter_secure_storage
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class javax.crypto.** { *; }
