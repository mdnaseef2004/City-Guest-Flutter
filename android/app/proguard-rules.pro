# Flutter Engine Rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.provider.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep all plugin classes and generated registries
-keep class io.flutter.plugins.GeneratedPluginRegistrant { *; }
-keep class com.markazknowledgecity.cityguest.MainActivity { *; }

# Ignore warnings for missing compileOnly third-party references during R8 optimization
-dontwarn **
-dontnote **
-ignorewarnings

# Keep Gson / JSON model field names & runtime annotations
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*, SourceFile, LineNumberTable
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# Supabase & Networking
-keep class com.supabase.** { *; }
-keep class io.supabase.** { *; }

# Firebase & Google Play Services
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }

# ML Kit Text Recognition
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.odml.** { *; }

# OneSignal & Notifications
-keep class com.onesignal.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Voice, TTS, File Picker & Printing Plugins
-keep class com.csdcorp.** { *; }
-keep class com.tundralabs.** { *; }
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class net.nfdk.** { *; }
-keep class com.printing.** { *; }
