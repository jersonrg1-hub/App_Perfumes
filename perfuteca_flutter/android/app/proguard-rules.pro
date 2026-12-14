# Flutter — reglas base incluidas automáticamente por el plugin.
# Solo agregar reglas para packages que usen reflexión o JNI.

# Gson / JSON (usado internamente por algunos packages)
-keepattributes Signature
-keepattributes *Annotation*
-dontwarn sun.misc.**
-keep class com.google.gson.** { *; }

# shared_preferences
-keep class io.flutter.plugins.sharedpreferences.** { *; }

# connectivity_plus
-keep class dev.fluttercommunity.plus.connectivity.** { *; }

# url_launcher
-keep class io.flutter.plugins.urllauncher.** { *; }

# cached_network_image / flutter_cache_manager
-keep class com.baseflow.cachemanager.** { *; }

# path_provider
-keep class io.flutter.plugins.pathprovider.** { *; }

# Mantener clases de excepciones para stack traces legibles
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# ML Kit text recognition: solo se empaqueta el modelo latino; los demás
# scripts son compileOnly en el plugin y R8 no debe exigir sus clases.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
