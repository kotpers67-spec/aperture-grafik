# Flutter & embedding
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# sqflite
-keep class com.tekartik.sqflite.** { *; }

# flutter_local_notifications & Gson/scheduled receivers
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*

# open_filex
-keep class com.crazecoder.openfile.** { *; }
