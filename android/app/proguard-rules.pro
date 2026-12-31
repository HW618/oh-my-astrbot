# Flutter embedding & plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Native Android chat chrome
-keep class app.ohmyastrbot.oh_my_astrbot.** { *; }

# JNIgen (used by shared_preferences_android & path_provider_android)
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }

# flutter_secure_storage & Tink
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.** { *; }

# file_picker, speech_to_text, flutter_tts, share_plus
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class com.eyedeadevelopment.fluttertts.** { *; }
-keep class dev.fluttercommunity.plus.share.** { *; }

-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

-dontwarn javax.annotation.**
-dontwarn com.google.crypto.tink.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-dontwarn com.google.android.play.core.**
